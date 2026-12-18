/**
 * Expert-side features that need the server:
 *   - onExpertPresence: pushes "X is online now" to users who tapped
 *     "Notify me" on that expert (users/{uid}.notifyExperts).
 *   - rateSession: a star rating after a session with an expert. Only the
 *     person who was billed for that session can rate it, once, so ratings
 *     come from real sessions. Totals go to expertStats/{expertUid}, which
 *     the app reads and nobody but this function writes.
 *   - requestPayout: an expert withdraws their earnings (billing.js credits
 *     them per paid minute). It becomes a payoutRequests/ doc that the team
 *     pays by hand (UPI/bank) and then marks status "paid" in the console.
 */
const { onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const logger = require("firebase-functions/logger");
const admin = require("firebase-admin");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");

const db = () => getFirestore();

// Same as ExpertProfile.kt: the expert's app checks in every minute; three missed → offline.
const PRESENCE_TIMEOUT_MS = 3 * 60 * 1000;
const HEARTBEAT_MS = 60 * 1000;

exports.onExpertPresence = onDocumentUpdated("experts/{expertUid}", async (event) => {
  const before = event.data?.before.data() || {};
  const after = event.data?.after.data() || {};
  const now = Date.now();
  const isPresent = after.online !== false && now - (after.lastSeenMillis || 0) < PRESENCE_TIMEOUT_MS;
  // Before this write they counted as present if switched on and their last
  // check-in was recent enough (allowing for the minute between check-ins).
  const wasPresent = before.online !== false && now - (before.lastSeenMillis || 0) < PRESENCE_TIMEOUT_MS + HEARTBEAT_MS;
  if (!isPresent || wasPresent) return;

  const { expertUid } = event.params;
  const waiting = await db().collection("users").where("notifyExperts", "array-contains", expertUid).limit(200).get();
  if (waiting.empty) return;
  const name = after.name || "Your expert";
  const title = `${name} is online now`;
  const body = "Tap to start a chat or video call.";

  await Promise.all(waiting.docs.map(async (doc) => {
    const user = doc.data() || {};
    await doc.ref.update({ notifyExperts: FieldValue.arrayRemove(expertUid) }).catch(() => {});
    await doc.ref.collection("notifications").add({
      type: "expert_online",
      expertUid,
      actorName: name,
      actorPhoto: after.photo || "",
      title,
      body,
      createdAtMillis: now,
      read: false,
    });
    if (!user.fcmToken) return;
    try {
      await admin.messaging().send({
        token: user.fcmToken,
        data: { type: "expert_online", toUid: doc.id, expertUid, title, body },
        android: { priority: "high" },
        // iPhones only show pushes with a visible alert; Android ignores this.
        apns: { payload: { aps: { alert: { title, body }, sound: "default" } } },
      });
    } catch (e) {
      logger.warn(`Couldn't push expert_online to ${doc.id}`, e);
    }
  }));
});

/**
 * rateSession({ sessionId, stars: 1-5, comment? }) -> { ok: true }
 * sessionId is the billing session (billingSessions/) of a call with an expert.
 */
exports.rateSession = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");
  const { sessionId } = request.data || {};
  const stars = Math.round(Number(request.data?.stars));
  if (typeof sessionId !== "string" || !/^[A-Za-z0-9_-]{8,64}$/.test(sessionId)) {
    throw new HttpsError("invalid-argument", "Bad session.");
  }
  if (!(stars >= 1 && stars <= 5)) throw new HttpsError("invalid-argument", "Pick 1 to 5 stars.");
  const comment = String(request.data?.comment || "").slice(0, 500);

  const sessionRef = db().doc(`billingSessions/${sessionId}`);
  await db().runTransaction(async (tx) => {
    const snap = await tx.get(sessionRef);
    const s = snap.data();
    if (!s || s.uid !== uid || s.kind !== "expert" || !s.targetId) {
      throw new HttpsError("failed-precondition", "Only a session you had with an expert can be rated.");
    }
    if ((s.minutes || 0) < 1) throw new HttpsError("failed-precondition", "This session was too short to rate.");
    if (s.rated) throw new HttpsError("already-exists", "You've already rated this session.");

    tx.update(sessionRef, { rated: stars, updatedAt: FieldValue.serverTimestamp() });
    tx.set(db().doc(`expertReviews/${sessionId}`), {
      expertUid: s.targetId,
      uid,
      stars,
      comment,
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.set(db().doc(`expertStats/${s.targetId}`), {
      ratingSum: FieldValue.increment(stars),
      ratingCount: FieldValue.increment(1),
      likes: FieldValue.increment(stars >= 4 ? 1 : 0),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  });
  return { ok: true };
});

const MIN_PAYOUT_PAISE = 100 * 100;

/** requestPayout({ upiId }) -> { amountPaise } */
exports.requestPayout = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");
  const upiId = String(request.data?.upiId || "").trim();
  if (!/^[A-Za-z0-9._-]{2,64}@[A-Za-z][A-Za-z0-9.-]{1,64}$/.test(upiId)) {
    throw new HttpsError("invalid-argument", "Enter a valid UPI ID, like name@okbank.");
  }
  const expert = await db().doc(`experts/${uid}`).get();
  if (!expert.exists) throw new HttpsError("permission-denied", "Only partner accounts have earnings.");

  const earningsRef = db().doc(`expertEarnings/${uid}`);
  return db().runTransaction(async (tx) => {
    const earnings = (await tx.get(earningsRef)).data() || {};
    const amountPaise = earnings.balancePaise || 0;
    if (amountPaise < MIN_PAYOUT_PAISE) {
      throw new HttpsError("failed-precondition", "You can withdraw once you've earned at least ₹100.");
    }
    tx.set(db().collection("payoutRequests").doc(), {
      expertUid: uid,
      expertName: expert.data().name || "",
      amountPaise,
      upiId,
      status: "requested",
      createdAt: FieldValue.serverTimestamp(),
      createdAtMillis: Date.now(),
    });
    tx.set(earningsRef, {
      balancePaise: FieldValue.increment(-amountPaise),
      upiId,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return { amountPaise };
  });
});

/**
 * expertSignIn — the Partner app's "Expert ID" sign-in tab (design: Expert ID
 * + password). Takes { expertId, password }, finds the expert the admin gave
 * that ID (experts/{uid}.expertId, set on approval) and checks the password
 * against their account. Only when it's right does it return the account's
 * email, which the app then signs in with as usual — so nobody can turn an
 * Expert ID into an email address without the password. Any failure gets the
 * same answer, so it doesn't reveal which IDs exist.
 */
exports.expertSignIn = onCall(async (request) => {
  const expertId = String(request.data?.expertId || "").trim().toUpperCase();
  const password = String(request.data?.password || "");
  if (!/^VT-EXP-\d{3,}$/.test(expertId) || !password) {
    throw new HttpsError("invalid-argument", "Enter your Expert ID and password");
  }
  const wrong = () => new HttpsError("permission-denied", "Wrong Expert ID or password");

  const snap = await db().collection("experts").where("expertId", "==", expertId).limit(2).get();
  if (snap.size !== 1) {
    if (snap.size > 1) logger.error("Expert ID used by more than one expert", { expertId });
    throw wrong();
  }
  let email;
  try {
    email = (await admin.auth().getUser(snap.docs[0].id)).email;
  } catch (e) {
    throw wrong();
  }
  if (!email) throw wrong();

  const res = await fetch(
    "https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=" + process.env.AUTH_API_KEY,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, password, returnSecureToken: false }),
    }
  );
  if (!res.ok) {
    const reason = (await res.json().catch(() => ({})))?.error?.message || res.status;
    if (String(reason).startsWith("TOO_MANY_ATTEMPTS")) {
      throw new HttpsError("resource-exhausted", "Too many attempts. Try again later or use Mobile OTP.");
    }
    if (reason === "USER_DISABLED") throw new HttpsError("permission-denied", "This account has been disabled");
    if (reason !== "INVALID_LOGIN_CREDENTIALS" && reason !== "INVALID_PASSWORD") {
      logger.warn("expertSignIn password check failed", { reason });
    }
    throw wrong();
  }
  return { email };
});
