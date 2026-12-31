/**
 * Wallet and per-minute billing.
 *
 * Money only ever changes here, on the server:
 *   - verifyPlayPurchase: a Google Play top-up is checked with the Play
 *     Developer API and credited to wallets/{uid}, once per purchase.
 *   - verifyApplePurchase: the same for an App Store top-up from the iPhone
 *     app; Apple's signed transaction is checked against Apple's root
 *     certificates (apple-certs/) and credited to the same wallet.
 *   - billingTick: the app calls this when a paid session with an expert
 *     starts and then once a minute. Each call pays for the next minute at
 *     the per-minute rate, from the balance. Anayra (AI chat, AI call, room
 *     scan) is free with no limit: an "agent" tick charges nothing and
 *     touches nothing, so apps older than that change stop charging too, and
 *     freeSecondsPerDay no longer applies to anything.
 *
 * The app can read its own wallet and transactions but can't write them
 * (firestore.rules), so a modified app can't add money.
 *
 * Each paid minute with an expert also credits the expert's share
 * (expertSharePercent) to expertEarnings/{expertUid}, in paise; experts
 * withdraw it with requestPayout (experts.js), paid out by hand.
 *
 * Each expert sets their own price per minute (experts/{uid}.videoRatePerMin
 * and chatRatePerMin, between MIN_RATE and MAX_RATE); experts without one are
 * billed at expertRatePerMin. A session keeps the price it started at.
 *
 * Defaults can be changed without a release in Firestore at config/billing:
 *   { agentRatePerMin: 5, expertRatePerMin: 5, freeSecondsPerDay: 600, expertSharePercent: 75 }
 */
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const logger = require("firebase-functions/logger");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { GoogleAuth } = require("google-auth-library");
const crypto = require("crypto");
const fs = require("fs");
const path = require("path");
const { SignedDataVerifier, Environment } = require("@apple/app-store-server-library");

const PACKAGE_NAME = "com.vastutalks.app";
/** The iPhone app (ios branch, project.yml). */
const IOS_BUNDLE_ID = "com.vastucompany.vastutalks";
/**
 * The iPhone app's Apple ID: the number under App Store Connect → the app →
 * App Information → General Information → Apple ID. Needed to accept
 * real (Production) purchases; until it's filled in only Sandbox/TestFlight
 * purchases can be credited.
 */
const APPLE_APP_ID = 6845352319;

/** Play Console in-app product id -> rupees credited (amount + bonus). Keep in sync with Wallet.kt. */
const TOP_UPS = {
  wallet_500: 500,
  wallet_1000: 1000 + 100,
  wallet_2000: 2000 + 250,
  wallet_5000: 5000 + 750,
};

const DEFAULTS = { agentRatePerMin: 5, expertRatePerMin: 5, freeSecondsPerDay: 10 * 60, expertSharePercent: 75 };
/** The prices an expert can set, rupees per minute (same bounds as ExpertProfile.kt). */
const MIN_RATE = 1;
const MAX_RATE = 99999; // no real maximum (design); same bound as ExpertProfile.kt
const MINUTE_MS = 60 * 1000;

const db = () => getFirestore();
const playAuth = new GoogleAuth({ scopes: ["https://www.googleapis.com/auth/androidpublisher"] });

/** The id the app attaches to each purchase, so a purchase can only be credited to the account that made it. */
const accountIdFor = (uid) => crypto.createHash("sha256").update(uid).digest("hex");

/**
 * The iPhone app's appAccountToken for a uid: the first 16 bytes of
 * sha256(uid) written as a UUID (AppStoreBilling.accountToken in the app).
 */
const appAccountTokenFor = (uid) => {
  const h = crypto.createHash("sha256").update(uid).digest("hex").slice(0, 32);
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
};

/** "2026-12-05" in India, where the free minutes reset. */
const indiaDay = (millis) => new Date(millis + 5.5 * 60 * MINUTE_MS).toISOString().slice(0, 10);

let cachedConfig = null;
let cachedAt = 0;
async function billingConfig() {
  if (cachedConfig && Date.now() - cachedAt < 5 * MINUTE_MS) return cachedConfig;
  const snap = await db().doc("config/billing").get().catch(() => null);
  cachedConfig = { ...DEFAULTS, ...(snap?.data() || {}) };
  cachedAt = Date.now();
  return cachedConfig;
}

async function playApi(path, method = "GET") {
  const client = await playAuth.getClient();
  const url = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PACKAGE_NAME}/purchases/products/${path}`;
  const res = await client.request({ url, method, validateStatus: () => true });
  return res;
}

/**
 * verifyPlayPurchase({ productId, purchaseToken }) -> { credited, balance }
 *
 * Safe to call more than once for the same purchase (the app retries
 * unfinished purchases on start): the token is recorded in playPurchases/
 * and only the first call credits.
 */
exports.verifyPlayPurchase = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to add money.");
  const { productId, purchaseToken } = request.data || {};
  const credit = TOP_UPS[productId];
  if (!credit) throw new HttpsError("invalid-argument", "Unknown top-up.");
  if (typeof purchaseToken !== "string" || purchaseToken.length < 10 || purchaseToken.length > 4096) {
    throw new HttpsError("invalid-argument", "Missing purchase token.");
  }

  const res = await playApi(`${encodeURIComponent(productId)}/tokens/${encodeURIComponent(purchaseToken)}`);
  if (res.status !== 200) {
    logger.error("Play purchase lookup failed", { status: res.status, body: res.data, uid, productId });
    // 401/403: the functions' service account hasn't been given access in Play Console.
    throw new HttpsError("unavailable", "Couldn't confirm the payment with Google Play. It will be retried.");
  }
  const purchase = res.data;
  if (purchase.purchaseState === 2) throw new HttpsError("failed-precondition", "The payment is still pending.");
  if (purchase.purchaseState !== 0) throw new HttpsError("failed-precondition", "This payment was cancelled.");
  if (purchase.obfuscatedExternalAccountId && purchase.obfuscatedExternalAccountId !== accountIdFor(uid)) {
    throw new HttpsError("permission-denied", "This payment belongs to another account.");
  }

  const quantity = Math.max(1, Number(purchase.quantity) || 1);
  const amount = credit * quantity;
  const tokenId = crypto.createHash("sha256").update(purchaseToken).digest("hex");
  const walletRef = db().doc(`wallets/${uid}`);

  const result = await db().runTransaction(async (tx) => {
    const purchaseRef = db().doc(`playPurchases/${tokenId}`);
    const [done, wallet] = await Promise.all([tx.get(purchaseRef), tx.get(walletRef)]);
    const balance = wallet.data()?.balance || 0;
    if (done.exists) return { credited: false, balance };

    tx.set(purchaseRef, {
      uid, productId, quantity, amount,
      orderId: purchase.orderId || null,
      test: purchase.purchaseType === 0,
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.set(walletRef, { balance: balance + amount, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    tx.set(walletRef.collection("transactions").doc(`play_${tokenId.slice(0, 32)}`), {
      amount,
      title: "Added to wallet",
      method: "Google Play",
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { credited: true, balance: balance + amount };
  });

  // Consume it so the same pack can be bought again. The app consumes too;
  // whichever runs second just fails harmlessly.
  if (purchase.consumptionState !== 1) {
    const consumed = await playApi(`${encodeURIComponent(productId)}/tokens/${encodeURIComponent(purchaseToken)}:consume`, "POST");
    if (consumed.status >= 300) logger.warn("Play consume failed", { status: consumed.status, body: consumed.data });
  }
  return result;
});

let appleRoots = null;
const appleVerifiers = {};
function appleVerifier(environment) {
  if (!appleRoots) {
    const dir = path.join(__dirname, "apple-certs");
    appleRoots = fs.readdirSync(dir).filter((f) => f.endsWith(".cer")).map((f) => fs.readFileSync(path.join(dir, f)));
  }
  if (!appleVerifiers[environment]) {
    appleVerifiers[environment] = new SignedDataVerifier(
      appleRoots, true, environment, IOS_BUNDLE_ID,
      environment === Environment.PRODUCTION ? APPLE_APP_ID : undefined,
    );
  }
  return appleVerifiers[environment];
}

/** The environment a signed transaction claims, read before verifying it (to pick the verifier). */
function claimedEnvironment(jws) {
  try {
    const payload = JSON.parse(Buffer.from(jws.split(".")[1], "base64url").toString("utf8"));
    return payload.environment === "Sandbox" ? Environment.SANDBOX
      : payload.environment === "Xcode" ? Environment.XCODE : Environment.PRODUCTION;
  } catch (e) {
    return Environment.PRODUCTION;
  }
}

/**
 * verifyApplePurchase({ signedTransaction }) -> { credited, balance }
 *
 * signedTransaction is StoreKit 2's JWS for a consumable "wallet_…" purchase.
 * Safe to call more than once for the same purchase: the transaction id is
 * recorded in applePurchases/ and only the first call credits.
 */
exports.verifyApplePurchase = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to add money.");
  const jws = request.data?.signedTransaction;
  if (typeof jws !== "string" || jws.length < 100 || jws.length > 20000) {
    throw new HttpsError("invalid-argument", "Missing purchase.");
  }

  const environment = claimedEnvironment(jws);
  if (environment === Environment.PRODUCTION && !APPLE_APP_ID) {
    logger.error("APPLE_APP_ID isn't set in functions/billing.js, so App Store purchases can't be verified yet", { uid });
    throw new HttpsError("unavailable", "Couldn't confirm the payment with the App Store. It will be retried.");
  }
  let tx;
  try {
    tx = await appleVerifier(environment).verifyAndDecodeTransaction(jws);
  } catch (e) {
    logger.error("Apple transaction didn't verify", { uid, environment, error: String(e?.message || e), status: e?.status });
    throw new HttpsError("invalid-argument", "This payment couldn't be confirmed.");
  }

  const credit = TOP_UPS[tx.productId];
  if (!credit) throw new HttpsError("invalid-argument", "Unknown top-up.");
  if (tx.revocationDate) throw new HttpsError("failed-precondition", "This payment was refunded.");
  if (tx.appAccountToken && tx.appAccountToken.toLowerCase() !== appAccountTokenFor(uid)) {
    throw new HttpsError("permission-denied", "This payment belongs to another account.");
  }

  const quantity = Math.max(1, Number(tx.quantity) || 1);
  const amount = credit * quantity;
  const transactionId = String(tx.transactionId);
  const walletRef = db().doc(`wallets/${uid}`);

  return db().runTransaction(async (t) => {
    const purchaseRef = db().doc(`applePurchases/${transactionId}`);
    const [done, wallet] = await Promise.all([t.get(purchaseRef), t.get(walletRef)]);
    const balance = wallet.data()?.balance || 0;
    if (done.exists) return { credited: false, balance };

    t.set(purchaseRef, {
      uid, productId: tx.productId, quantity, amount,
      originalTransactionId: String(tx.originalTransactionId || transactionId),
      test: tx.environment !== "Production",
      createdAt: FieldValue.serverTimestamp(),
    });
    t.set(walletRef, { balance: balance + amount, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    t.set(walletRef.collection("transactions").doc(`apple_${transactionId}`), {
      amount,
      title: "Added to wallet",
      method: "App Store",
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { credited: true, balance: balance + amount };
  });
});

/**
 * billingTick({ sessionId, kind: "agent" | "expert", targetId, label, mode?: "chat" | "video" })
 *   -> { allowed, balance, ratePerMin, freeMinute, freeSecondsLeft, sessionCost, paidForMs }
 *
 * Pays for the next minute of a session. A call while the current minute is
 * still paid for charges nothing, so retries and duplicate calls are safe.
 * allowed: false means there are no free minutes left and the balance is
 * below one minute; the app then stops the session and offers Add money.
 */
exports.billingTick = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");
  const { sessionId, kind, targetId } = request.data || {};
  if (typeof sessionId !== "string" || !/^[A-Za-z0-9_-]{8,64}$/.test(sessionId)) {
    throw new HttpsError("invalid-argument", "Bad session id.");
  }
  if (kind !== "agent" && kind !== "expert") throw new HttpsError("invalid-argument", "Bad session kind.");
  const label = String(request.data?.label || (kind === "agent" ? "Chat with Anayra" : "Expert call")).slice(0, 60);
  const mode = request.data?.mode === "chat" ? "chat" : "video";

  // Anayra (AI chat, AI call, room scan) is free with no limit: charge
  // nothing, open no session and leave the wallet alone. Apps older than
  // this release still call billingTick for agent sessions, so they are
  // answered here rather than at the client, and stop being charged too.
  // Only human expert sessions are billed.
  if (kind === "agent") {
    const walletSnap = await db().doc(`wallets/${uid}`).get();
    return {
      allowed: true,
      balance: walletSnap.get("balance") || 0,
      ratePerMin: 0,
      freeMinute: true,
      freeSecondsLeft: 24 * 60 * 60,
      sessionCost: 0,
      paidForMs: MINUTE_MS,
    };
  }

  const config = await billingConfig();
  const defaultRate = Number(kind === "agent" ? config.agentRatePerMin : config.expertRatePerMin) || 0;
  // Only Anayra has free minutes; time with an expert is paid from the first minute.
  const dailyFree = Number(config.freeSecondsPerDay) || 0;
  const freeTotal = kind === "agent" ? dailyFree : 0;

  const walletRef = db().doc(`wallets/${uid}`);
  const sessionRef = db().doc(`billingSessions/${sessionId}`);
  const expertUid = kind === "expert" && typeof targetId === "string" && /^[A-Za-z0-9]{10,128}$/.test(targetId) ? targetId : null;
  const expertRef = expertUid ? db().doc(`experts/${expertUid}`) : null;

  return db().runTransaction(async (tx) => {
    const [walletSnap, sessionSnap, expertSnap] = await Promise.all([
      tx.get(walletRef), tx.get(sessionRef), expertRef ? tx.get(expertRef) : Promise.resolve(null),
    ]);
    const now = Date.now();
    const today = indiaDay(now);
    const wallet = walletSnap.data() || {};
    const session = sessionSnap.data();
    if (session && session.uid !== uid) throw new HttpsError("permission-denied", "Not your session.");
    // The price this session started at; otherwise the expert's own price for this kind of session.
    const own = expertSnap?.exists ? Number(expertSnap.get(mode === "chat" ? "chatRatePerMin" : "videoRatePerMin")) : 0;
    const rate = typeof session?.ratePerMin === "number" ? session.ratePerMin
      : (Number.isFinite(own) && own > 0 ? Math.min(MAX_RATE, Math.max(MIN_RATE, Math.round(own))) : defaultRate);

    let balance = wallet.balance || 0;
    const usedToday = wallet.freeDay === today ? (wallet.freeSecondsUsed || 0) : 0;
    let freeUsed = usedToday;
    const sessionCost = session?.cost || 0;
    const state = (extra) => ({
      balance,
      ratePerMin: rate,
      freeSecondsLeft: Math.max(0, freeTotal - freeUsed),
      sessionCost,
      ...extra,
    });

    // This minute is already paid for (or free): nothing to do yet.
    if (session && now < session.paidUntil - 5000) {
      return state({ allowed: true, freeMinute: !!session.lastMinuteFree, paidForMs: session.paidUntil - now });
    }

    let freeMinute = false;
    let charge = 0;
    if (freeUsed + 60 <= freeTotal) {
      freeUsed += 60;
      freeMinute = true;
    } else if (rate <= 0 || balance >= rate) {
      charge = rate;
      balance -= rate;
    } else {
      if (session) tx.update(sessionRef, { endedForBalance: true, updatedAt: FieldValue.serverTimestamp() });
      return state({ allowed: false, freeMinute: false, paidForMs: 0 });
    }

    const paidUntil = now + MINUTE_MS;
    tx.set(walletRef, {
      balance,
      freeDay: today,
      freeSecondsUsed: kind === "agent" ? freeUsed : usedToday,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    tx.set(sessionRef, {
      uid, kind, label, mode, ratePerMin: rate,
      targetId: typeof targetId === "string" ? targetId.slice(0, 128) : null,
      ...(session ? {} : { startedAt: FieldValue.serverTimestamp() }),
      paidUntil,
      lastMinuteFree: freeMinute,
      minutes: FieldValue.increment(1),
      freeMinutes: FieldValue.increment(freeMinute ? 1 : 0),
      cost: sessionCost + charge,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    // The expert's share of this minute (only for a real expert account, never to yourself).
    if (charge > 0 && expertSnap?.exists && expertUid !== uid) {
      const share = Math.min(100, Math.max(0, Number(config.expertSharePercent) || 0));
      const paise = Math.round(charge * share);
      if (paise > 0) {
        const earningsRef = db().doc(`expertEarnings/${expertUid}`);
        tx.set(earningsRef, {
          balancePaise: FieldValue.increment(paise),
          totalPaise: FieldValue.increment(paise),
          updatedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
        tx.set(earningsRef.collection("entries").doc(`session_${sessionId}`), {
          paise: FieldValue.increment(paise),
          minutes: FieldValue.increment(1),
          clientName: String(request.auth.token?.name || "Client").slice(0, 60),
          kind: mode,
          ...(sessionCost === 0 ? { createdAt: FieldValue.serverTimestamp(), createdAtMillis: now } : {}),
          updatedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
      }
    }
    if (charge > 0) {
      // One line per session in the user's history, growing as it goes.
      tx.set(walletRef.collection("transactions").doc(`session_${sessionId}`), {
        amount: -(sessionCost + charge),
        title: label,
        method: "Wallet",
        kind,
        ...(sessionCost === 0 ? { createdAt: FieldValue.serverTimestamp() } : {}),
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
    return {
      allowed: true,
      balance,
      ratePerMin: rate,
      freeMinute,
      freeSecondsLeft: Math.max(0, freeTotal - freeUsed),
      sessionCost: sessionCost + charge,
      paidForMs: MINUTE_MS,
    };
  });
});

exports.accountIdFor = accountIdFor;
