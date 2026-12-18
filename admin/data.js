// Firebase access for the admin console: sign-in, loading every collection the
// dashboard shows, and the few writes an admin makes (approve / reject /
// request info, suspend an expert, block a user, notes and checklist).
import { initializeApp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js";
import {
  getAuth, signInWithEmailAndPassword, signOut, onAuthStateChanged, sendPasswordResetEmail,
  sendEmailVerification, setPersistence, browserLocalPersistence, browserSessionPersistence,
  getMultiFactorResolver, PhoneAuthProvider, PhoneMultiFactorGenerator, RecaptchaVerifier,
} from "https://www.gstatic.com/firebasejs/10.12.2/firebase-auth.js";
import {
  getFirestore, collection, getDocs, doc, getDoc, setDoc, updateDoc, addDoc, query, orderBy, limit, onSnapshot,
} from "https://www.gstatic.com/firebasejs/10.12.2/firebase-firestore.js";
import { firebaseConfig, ADMIN_EMAILS } from "./config.js";

const app = initializeApp(firebaseConfig);
export const auth = getAuth(app);
const db = getFirestore(app);

export const isAdminEmail = (u) => !!u && !!u.email && ADMIN_EMAILS.includes(u.email.toLowerCase());
export const watchAuth = (cb) => onAuthStateChanged(auth, cb);

const SIGNED_IN_AT = "vtAdminSignedInAt";
const EIGHT_HOURS = 8 * 3600 * 1000;

/** Signs out a "keep me signed in" session after 8 hours. */
export function sessionExpired() {
  const at = Number(localStorage.getItem(SIGNED_IN_AT) || 0);
  return at > 0 && Date.now() - at > EIGHT_HOURS;
}

/**
 * Email + password. Resolves { ok } or { mfa } when the account has a phone
 * second factor (the code step), or rejects with a readable message.
 */
export async function signIn(email, password, keep) {
  localStorage.removeItem(SIGNED_IN_AT);
  await setPersistence(auth, keep ? browserLocalPersistence : browserSessionPersistence);
  try {
    const cred = await signInWithEmailAndPassword(auth, email, password);
    return finish(cred.user, keep);
  } catch (e) {
    if (e && e.code === "auth/multi-factor-auth-required") {
      const resolver = getMultiFactorResolver(auth, e);
      const hint = resolver.hints.find((h) => h.factorId === PhoneMultiFactorGenerator.FACTOR_ID);
      if (!hint) throw new Error("This account’s second step isn’t supported here.");
      const verificationId = await sendMfaCode(resolver, hint);
      return { mfa: { resolver, hint, verificationId, phone: hint.phoneNumber || "", keep } };
    }
    throw new Error(authMessage(e));
  }
}

let recaptcha = null;
async function sendMfaCode(resolver, hint) {
  if (!recaptcha) recaptcha = new RecaptchaVerifier(auth, "recaptcha", { size: "invisible" });
  return new PhoneAuthProvider(auth).verifyPhoneNumber({ multiFactorHint: hint, session: resolver.session }, recaptcha);
}
export async function resendMfaCode(mfa) {
  return { ...mfa, verificationId: await sendMfaCode(mfa.resolver, mfa.hint) };
}
export async function verifyMfaCode(mfa, code) {
  try {
    const cred = PhoneAuthProvider.credential(mfa.verificationId, code);
    const res = await mfa.resolver.resolveSignIn(PhoneMultiFactorGenerator.assertion(cred));
    return finish(res.user, mfa.keep);
  } catch (e) {
    throw new Error(e && e.code === "auth/invalid-verification-code" ? "That code isn’t right. Check it and try again." : authMessage(e));
  }
}

async function finish(user, keep) {
  if (!isAdminEmail(user)) {
    await signOut(auth);
    throw new Error("This account doesn’t have admin access. Ask your team lead to add you.");
  }
  if (!user.emailVerified) {
    await sendEmailVerification(user).catch(() => {});
    await signOut(auth);
    throw new Error("Verify your email first: we’ve sent a link to " + user.email + ". Then sign in again.");
  }
  if (keep) localStorage.setItem(SIGNED_IN_AT, String(Date.now())); else localStorage.removeItem(SIGNED_IN_AT);
  return { ok: true };
}

export async function logOut() { localStorage.removeItem(SIGNED_IN_AT); await signOut(auth); }
export async function resetPassword(email) { await sendPasswordResetEmail(auth, email); }

function authMessage(e) {
  const c = (e && e.code) || "";
  if (c.includes("invalid-credential") || c.includes("wrong-password") || c.includes("user-not-found")) return "Email or password is incorrect.";
  if (c.includes("too-many-requests")) return "Too many attempts. Wait a few minutes and try again.";
  if (c.includes("network")) return "No connection. Check your internet and try again.";
  return (e && e.message) || "Couldn’t sign in. Try again.";
}

// ---------------------------------------------------------------------------
// Loading
// ---------------------------------------------------------------------------

const all = async (name) => {
  try { return (await getDocs(collection(db, name))).docs.map((d) => ({ id: d.id, ...d.data() })); }
  catch (e) { console.warn("Couldn't read " + name, e); return null; }
};
const millis = (v) => (v && typeof v.toMillis === "function" ? v.toMillis() : typeof v === "number" ? v : 0);

/** Every collection the dashboard needs, in one go. Missing ones (no access) come back empty and are listed in `failed`. */
export async function loadAll() {
  const names = ["users", "experts", "wallets", "billingSessions", "expertEarnings", "payoutRequests", "expertStats", "adminReviews", "adminFlags", "playPurchases", "applePurchases"];
  const res = await Promise.all(names.map(all));
  const out = {}, failed = [];
  names.forEach((n, i) => { out[n] = res[i] || []; if (!res[i]) failed.push(n); });
  let billing = {};
  try { billing = (await getDoc(doc(db, "config/billing"))).data() || {}; } catch (e) { /* defaults */ }
  out.billingSessions = out.billingSessions.map((s) => ({ ...s, at: millis(s.startedAt) || millis(s.updatedAt) }));
  out.playPurchases = out.playPurchases.map((p) => ({ ...p, at: millis(p.createdAt), store: "Google Play" }));
  out.applePurchases = out.applePurchases.map((p) => ({ ...p, at: millis(p.createdAt), store: "App Store" }));
  out.payoutRequests = out.payoutRequests.map((p) => ({ ...p, at: p.createdAtMillis || millis(p.createdAt) }));
  out.config = { expertRatePerMin: 5, agentRatePerMin: 5, expertSharePercent: 75, ...billing };
  out.failed = failed;
  return out;
}

export async function recentTransactions(uid) {
  try {
    const q = query(collection(db, "wallets", uid, "transactions"), orderBy("createdAt", "desc"), limit(4));
    return (await getDocs(q)).docs.map((d) => ({ ...d.data(), at: millis(d.data().createdAt) || millis(d.data().updatedAt) }));
  } catch (e) { return []; }
}

// ---------------------------------------------------------------------------
// Writes
// ---------------------------------------------------------------------------

/** Admin-only review record for an expert application (adminReviews/{uid}). */
export const saveReview = (uid, patch) => setDoc(doc(db, "adminReviews", uid), { ...patch, updatedAtMillis: Date.now() }, { merge: true });

export const setExpertFields = (uid, patch) => updateDoc(doc(db, "experts", uid), patch);

export const setUserFlag = (uid, patch) => setDoc(doc(db, "adminFlags", uid), { ...patch, updatedAtMillis: Date.now() }, { merge: true });

/** An in-app notification (the bell in the app), like the ones Cloud Functions write. */
/** kind "login" (approval, Resend login details) is also emailed with the Expert ID by onReviewNotification. */
export const notifyUser = (uid, title, body, kind = "") => addDoc(collection(db, "users", uid, "notifications"), {
  type: "review", postId: "", actorName: "Vastu Talks", actorPhoto: "", title, body, createdAtMillis: Date.now(), read: false,
  ...(kind ? { kind } : {}),
});

/**
 * Asks an applicant for more information by email, SMS and WhatsApp (the
 * onInfoRequested function sends them). Resolves with what happened on each
 * channel, e.g. { email: "sent", sms: "not set up", whatsapp: "failed: …" },
 * or null if the server hasn't answered within 30 s.
 */
export async function requestInfo(uid, items, message) {
  const ref = await addDoc(collection(db, "infoRequests"), { uid, items, message, createdAtMillis: Date.now() });
  return new Promise((resolve) => {
    let stop = () => {};
    const timer = setTimeout(() => { stop(); resolve(null); }, 30000);
    stop = onSnapshot(ref, (snap) => {
      const d = snap.data()?.delivery;
      if (d) { clearTimeout(timer); stop(); resolve(d); }
    }, () => { clearTimeout(timer); resolve(null); });
  });
}
