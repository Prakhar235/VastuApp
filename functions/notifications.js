// ---------------------------------------------------------------------------
// Email, SMS and WhatsApp messages sent by the server.
//
//  - onUserSignedUp / onExpertApplied: every new account emails the team
//    (TEAM_EMAILS below), with an expert's full application.
//  - onInfoRequested: when the admin console asks an expert applicant for more
//    information (it writes infoRequests/{id}), the request goes to the
//    applicant by email, SMS and WhatsApp. What happened on each channel is
//    written back onto the request as delivery.{email,sms,whatsapp}.
//
// Email goes through the Gmail account MAIL_FROM with an app password; SMS and
// WhatsApp through Twilio. Set the secrets once (a channel whose secret is
// "none" is skipped and recorded as "not set up"):
//   firebase functions:secrets:set MAIL_APP_PASSWORD
//   firebase functions:secrets:set TWILIO_ACCOUNT_SID
//   firebase functions:secrets:set TWILIO_AUTH_TOKEN
// and the plain settings in functions/.env (see the comments there).
// ---------------------------------------------------------------------------
const { onDocumentCreated, onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { defineSecret } = require("firebase-functions/params");
const logger = require("firebase-functions/logger");
const admin = require("firebase-admin");
const nodemailer = require("nodemailer");

const MAIL_APP_PASSWORD = defineSecret("MAIL_APP_PASSWORD");
const TWILIO_ACCOUNT_SID = defineSecret("TWILIO_ACCOUNT_SID");
const TWILIO_AUTH_TOKEN = defineSecret("TWILIO_AUTH_TOKEN");

/**
 * The "Update my application" link in a Request info email. It opens a page on
 * the main Firebase Hosting site (hosting/update.html), which hands over to the
 * app's Update your application screen (vastutalks://update-application?r=…).
 */
const updateLink = (requestId) => `https://vastu-app-1075f.web.app/update.html?r=${encodeURIComponent(requestId)}`;

/** Who hears about every new sign-up. */
const TEAM_EMAILS = ["prakharmishra930@gmail.com", "vastucompanyapp@gmail.com"];

const db = () => admin.firestore();
const env = (name) => (process.env[name] || "").trim();
const isSet = (v) => !!v && v.toLowerCase() !== "none";

function escapeHtml(s) {
  return String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}

// --- Email ------------------------------------------------------------------

function mailFrom() {
  return env("MAIL_FROM") || "vastucompanyapp@gmail.com";
}

/** Sends one email; returns "sent", "not set up" or "failed: …". */
async function sendEmail({ to, subject, text, html, replyTo }) {
  const password = MAIL_APP_PASSWORD.value();
  if (!isSet(password)) return "not set up";
  if (!to || (Array.isArray(to) && !to.length)) return "no email address";
  try {
    const transport = nodemailer.createTransport({
      service: "gmail",
      auth: { user: mailFrom(), pass: password.replace(/\s+/g, "") },
    });
    await transport.sendMail({ from: `Vastu Talks <${mailFrom()}>`, to, subject, text, html, replyTo });
    return "sent";
  } catch (e) {
    logger.error("Email failed", e);
    return "failed: " + (e.message || e);
  }
}

/** A plain table of label/value rows for the team emails. */
function detailsTable(rows) {
  const tr = rows
    .filter(([, v]) => v !== undefined && v !== null && v !== "")
    .map(([k, v]) => `<tr><td style="padding:4px 14px 4px 0;color:#718096;vertical-align:top">${escapeHtml(k)}</td><td style="padding:4px 0;color:#1A202C">${escapeHtml(v)}</td></tr>`)
    .join("");
  return `<table style="font:14px/1.45 -apple-system,Segoe UI,Roboto,sans-serif;border-collapse:collapse">${tr}</table>`;
}

function detailsText(rows) {
  return rows.filter(([, v]) => v !== undefined && v !== null && v !== "").map(([k, v]) => `${k}: ${v}`).join("\n");
}

function when(millis) {
  return new Date(millis || Date.now()).toLocaleString("en-IN", { timeZone: "Asia/Kolkata", dateStyle: "medium", timeStyle: "short" });
}

async function emailVerified(uid) {
  try {
    return (await admin.auth().getUser(uid)).emailVerified ? "Yes" : "Not yet (link sent)";
  } catch (e) {
    return "Unknown";
  }
}

// --- SMS and WhatsApp (Twilio) ------------------------------------------------

/** Posts one Twilio message; returns "sent", "not set up" or "failed: …". */
async function twilioSend(params) {
  const sid = TWILIO_ACCOUNT_SID.value();
  const token = TWILIO_AUTH_TOKEN.value();
  if (!isSet(sid) || !isSet(token)) return "not set up";
  try {
    const res = await fetch(`https://api.twilio.com/2010-04-01/Accounts/${sid}/Messages.json`, {
      method: "POST",
      headers: {
        Authorization: "Basic " + Buffer.from(`${sid}:${token}`).toString("base64"),
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: new URLSearchParams(params).toString(),
    });
    const body = await res.json().catch(() => ({}));
    if (!res.ok) return `failed: ${body.message || res.status}`;
    return "sent";
  } catch (e) {
    logger.error("Twilio send failed", e);
    return "failed: " + (e.message || e);
  }
}

async function sendSms(phone, text) {
  const from = env("TWILIO_SMS_FROM");
  if (!isSet(from)) return "not set up";
  if (!phone) return "no mobile number";
  return twilioSend({ From: from, To: phone, Body: text });
}

/**
 * WhatsApp only delivers a business's first message from an approved template.
 * With TWILIO_WHATSAPP_TEMPLATE set (a Twilio Content SID whose variables are
 * {{1}} name, {{2}} what's needed, {{3}} the message) that template is used;
 * without it the text goes as-is, which works with Twilio's WhatsApp sandbox.
 */
async function sendWhatsApp(phone, text, vars) {
  const from = env("TWILIO_WHATSAPP_FROM");
  if (!isSet(from)) return "not set up";
  if (!phone) return "no mobile number";
  const template = env("TWILIO_WHATSAPP_TEMPLATE");
  const params = { From: `whatsapp:${from.replace(/^whatsapp:/, "")}`, To: `whatsapp:${phone}` };
  if (isSet(template)) {
    params.ContentSid = template;
    params.ContentVariables = JSON.stringify(vars);
  } else {
    params.Body = text;
  }
  return twilioSend(params);
}

// --- Sign-ups -> team email ----------------------------------------------------

/** A client account. Experts are emailed from onExpertApplied with their application. */
exports.onUserSignedUp = onDocumentCreated(
  { document: "users/{uid}", secrets: [MAIL_APP_PASSWORD] },
  async (event) => {
    const u = event.data?.data();
    if (!u || u.role === "VASTU_EXPERT") return;
    const { uid } = event.params;
    const rows = [
      ["Name", u.name],
      ["Email", u.email],
      ["Email verified", await emailVerified(uid)],
      ["Mobile", u.phone],
      ["Signed up", when(u.createdAtMillis)],
      ["User ID", uid],
    ];
    await sendEmail({
      to: TEAM_EMAILS,
      subject: `New sign-up: ${u.name || u.email || uid}`,
      text: `A new user signed up on Vastu Talks.\n\n${detailsText(rows)}`,
      html: `<p style="font:15px -apple-system,Segoe UI,Roboto,sans-serif">A new user signed up on Vastu Talks.</p>${detailsTable(rows)}`,
    });
  }
);

/**
 * "Report" on a post, comment, chat or user (Apple guideline 1.2): every report
 * is emailed to the team, who should act on it within 24 hours (remove the
 * content, or block the user in the admin console).
 */
exports.onContentReported = onDocumentCreated(
  { document: "contentReports/{reportId}", secrets: [MAIL_APP_PASSWORD] },
  async (event) => {
    const r = event.data?.data();
    if (!r) return;
    const rows = [
      ["What", r.kind],
      ["Reason", r.reason],
      ["Note", r.note],
      ["Reported content", r.text],
      ["Reported user", `${r.targetName || ""} (${r.targetUid || "?"})`],
      ["Post ID", r.postId],
      ["Comment ID", r.commentId],
      ["Chat ID", r.chatId],
      ["Reported by", r.uid],
      ["When", when(r.createdAtMillis)],
      ["Report ID", event.params.reportId],
    ].filter(([, v]) => v !== undefined && v !== null && v !== "");
    await sendEmail({
      to: TEAM_EMAILS,
      subject: `Report: ${r.kind || "content"} – ${r.reason || "no reason"}`,
      text: `Someone reported content on Vastu Talks. Please review it within 24 hours.\n\n${detailsText(rows)}`,
      html: `<p style="font:15px -apple-system,Segoe UI,Roboto,sans-serif">Someone reported content on Vastu Talks. Please review it within 24 hours.</p>${detailsTable(rows)}`,
    });
  }
);

exports.onExpertApplied = onDocumentCreated(
  { document: "experts/{uid}", secrets: [MAIL_APP_PASSWORD] },
  async (event) => {
    const x = event.data?.data();
    if (!x) return;
    const { uid } = event.params;
    const user = (await db().collection("users").doc(uid).get()).data() || {};
    const rows = [
      ["Name", x.name],
      ["Email", x.email || user.email],
      ["Email verified", await emailVerified(uid)],
      ["Mobile", user.phone],
      ["Specialties", x.specialty],
      ["Experience", x.experienceYears ? `${x.experienceYears} years` : ""],
      ["City", x.city],
      ["Chat fee", x.chatRatePerMin ? `₹${x.chatRatePerMin}/min` : ""],
      ["Video fee", x.videoRatePerMin ? `₹${x.videoRatePerMin}/min` : ""],
      ["About", x.bio],
      ["Applied", when(x.createdAtMillis)],
      ["User ID", uid],
    ];
    await sendEmail({
      to: TEAM_EMAILS,
      subject: `New expert application: ${x.name || uid}`,
      text: `A new expert applied to Vastu Talks. Review it in the admin console: https://vastutalks-admin.web.app\n\n${detailsText(rows)}`,
      html: `<p style="font:15px -apple-system,Segoe UI,Roboto,sans-serif">A new expert applied to Vastu Talks. Review it in the <a href="https://vastutalks-admin.web.app">admin console</a>.</p>${detailsTable(rows)}`,
    });
  }
);

// --- Admin "Request info" -> applicant by email, SMS, WhatsApp -------------------

exports.onInfoRequested = onDocumentCreated(
  { document: "infoRequests/{id}", secrets: [MAIL_APP_PASSWORD, TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN] },
  async (event) => {
    const r = event.data?.data();
    if (!r || !r.uid) return;
    const user = (await db().collection("users").doc(r.uid).get()).data() || {};
    const expert = (await db().collection("experts").doc(r.uid).get()).data() || {};
    const name = user.name || expert.name || "there";
    const first = name.replace(/^Dr\.?\s+/i, "").split(" ")[0];
    const items = Array.isArray(r.items) ? r.items : [];
    const needed = items.join(", ");
    const message = (r.message || "").trim();
    const email = user.email || expert.email;
    const phone = user.phone;

    const link = updateLink(event.params.id);
    const text = `${message}\n\nNeeded: ${needed}.\n\nUpdate your application in the Vastu Talks app (your details are filled in, change what we asked for):\n${link}\n\nOr reply to this email. — Vastu Talks`;
    const shortText = `Vastu Talks: we need more information to review your expert application. Needed: ${needed}. Update it here: ${link}`;

    const [emailResult, smsResult, whatsappResult] = await Promise.all([
      sendEmail({
        to: email,
        replyTo: mailFrom(),
        subject: "We need a little more information — Vastu Talks",
        text,
        html: `<div style="font:15px/1.5 -apple-system,Segoe UI,Roboto,sans-serif;color:#1A202C;max-width:560px">
<p>${escapeHtml(message).replace(/\n/g, "<br>")}</p>
<p style="margin:18px 0 6px;font-weight:600">What we need</p>
<ul style="margin:0;padding-left:20px">${items.map((i) => `<li>${escapeHtml(i)}</li>`).join("")}</ul>
<p style="margin:22px 0"><a href="${link}" style="display:inline-block;background:#6C5CE7;color:#fff;text-decoration:none;font-weight:600;padding:12px 22px;border-radius:12px">Update my application</a></p>
<p style="color:#5B6475;font-size:13px">Open this on the phone with the Vastu Talks app. Your details are already filled in: change what we asked for and tap Send. You can also reply to this email. Your 24-hour review resumes once we have them.</p>
<p style="color:#718096">— The Vastu Talks team</p></div>`,
      }),
      sendSms(phone, shortText),
      sendWhatsApp(phone, `Namaste ${first}, ${message.replace(/^Namaste [^,]*,\s*/i, "")}\n\nNeeded: ${needed}.\n\nUpdate your application here: ${link}\n— Vastu Talks`, {
        1: first,
        2: needed,
        3: message,
      }),
    ]);

    await event.data.ref.update({
      delivery: { email: emailResult, sms: smsResult, whatsapp: whatsappResult },
      to: { email: email || "", phone: phone || "" },
      deliveredAtMillis: Date.now(),
    });
  }
);

// --- Admin messages -> phone push ----------------------------------------------

/**
 * The admin console saves its messages to an applicant (more info needed,
 * approved, rejected, login details) as in-app notifications of type
 * "review". This pushes each one to their phone too. Applicants are signed
 * out until approved; the app still shows it on the phone they applied from.
 */
exports.onReviewNotification = onDocumentCreated(
  { document: "users/{uid}/notifications/{id}", secrets: [MAIL_APP_PASSWORD] },
  async (event) => {
  const n = event.data?.data();
  if (!n || n.type !== "review") return;
  const { uid, id } = event.params;
  // Approval and "Resend login details" (kind "login") also go by email, with the Expert ID.
  if (n.kind === "login") await emailLoginDetails(uid);
  const fcmToken = (await db().collection("users").doc(uid).get()).data()?.fcmToken;
  if (!fcmToken) return;
  const title = n.title || "Vastu Talks";
  const body = n.body || "";
  try {
    await admin.messaging().send({
      token: fcmToken,
      data: { type: "review", toUid: uid, id, title, body },
      android: { priority: "high" },
      // iPhones only show pushes with a visible alert; Android ignores this.
      apns: { payload: { aps: { alert: { title, body }, sound: "default" } } },
    });
  } catch (e) {
    logger.warn(`Couldn't push review notification to ${uid}`, e);
  }
  }
);

/**
 * Emails an approved expert how to sign in to the Partner app: their Expert ID
 * (experts/{uid}.expertId, set by the admin console on approval) with the
 * password they chose when applying, or their mobile number with an OTP.
 */
async function emailLoginDetails(uid) {
  const user = (await db().collection("users").doc(uid).get()).data() || {};
  const expert = (await db().collection("experts").doc(uid).get()).data() || {};
  const email = user.email || expert.email;
  const name = user.name || expert.name || "there";
  const first = name.replace(/^Dr\.?\s+/i, "").split(" ")[0];
  const expertId = expert.expertId || "";
  const phone = user.phone || "";
  const ways = [
    expertId && `Expert ID tab: your Expert ID ${expertId} and the password you chose when you applied.`,
    phone && `Mobile OTP tab: your mobile number ${phone} and the code we text you.`,
  ].filter(Boolean);
  const text = `Namaste ${first},

Your Vastu Talks expert profile is approved. Clients can now find you in the app.
${expertId ? `\nYour Expert ID: ${expertId}\n` : ""}
To sign in: open the Vastu Talks app, tap "I'm a Vastu expert · Sign in to the Partner app", then use
${ways.map((w) => "- " + w).join("\n")}

Forgot your password? Tap "Forgot password?" on the sign-in screen.

— The Vastu Talks team`;
  const result = await sendEmail({
    to: email,
    replyTo: mailFrom(),
    subject: expertId ? `You're approved — your Expert ID is ${expertId}` : "You're approved — Vastu Talks Partner app",
    text,
    html: `<div style="font:15px/1.5 -apple-system,Segoe UI,Roboto,sans-serif;color:#1A202C;max-width:560px">
<p>Namaste ${escapeHtml(first)},</p>
<p>Your Vastu Talks expert profile is <b>approved</b>. Clients can now find you in the app.</p>
${expertId ? `<div style="margin:18px 0;padding:16px 18px;border-radius:14px;background:#F3F0FF;border:1px solid #DDD6FE">
<p style="margin:0;font-size:12px;font-weight:600;color:#5B4BC4;text-transform:uppercase;letter-spacing:.04em">Your Expert ID</p>
<p style="margin:4px 0 0;font:700 24px ui-monospace,Menlo,monospace;color:#1E1650;letter-spacing:.03em">${escapeHtml(expertId)}</p></div>` : ""}
<p style="margin:18px 0 6px;font-weight:600">How to sign in</p>
<p style="margin:0">Open the Vastu Talks app and tap <b>I’m a Vastu expert · Sign in to the Partner app</b>, then use</p>
<ul style="margin:6px 0 0;padding-left:20px">${ways.map((w) => `<li>${escapeHtml(w)}</li>`).join("")}</ul>
<p style="color:#5B6475;font-size:13px;margin-top:18px">Forgot your password? Tap “Forgot password?” on the sign-in screen.</p>
<p style="color:#718096">— The Vastu Talks team</p></div>`,
  });
  logger.info("Login details email", { uid, result });
}

// --- Applicant sent their update -> team email + admin console -----------------

/**
 * The app's Update your application screen saves the expert's new details and
 * then stamps infoRequests/{id}.respondedAtMillis (and .changed, what they
 * edited). This emails the team and puts the application back in the admin
 * console's Pending tab with a line in its history.
 */
exports.onInfoResponded = onDocumentUpdated(
  { document: "infoRequests/{id}", secrets: [MAIL_APP_PASSWORD] },
  async (event) => {
    const before = event.data?.before?.data() || {};
    const r = event.data?.after?.data();
    if (!r || !r.uid || !r.respondedAtMillis || r.respondedAtMillis === before.respondedAtMillis) return;
    const x = (await db().collection("experts").doc(r.uid).get()).data() || {};
    const changed = Array.isArray(r.changed) && r.changed.length ? r.changed.join(", ") : "no changes";

    const reviewRef = db().collection("adminReviews").doc(r.uid);
    await db().runTransaction(async (tx) => {
      const review = (await tx.get(reviewRef)).data() || {};
      const history = [...(review.history || []), {
        text: "Applicant updated their details · " + changed, at: Date.now(), dot: "#15803D", by: x.email || "applicant",
      }];
      tx.set(reviewRef, { status: "pending", history, updatedAtMillis: Date.now() }, { merge: true });
    });

    const rows = [
      ["Name", x.name],
      ["Changed", changed],
      ["Asked for", (r.items || []).join(", ")],
      ["Specialties", x.specialty],
      ["Experience", x.experienceYears ? `${x.experienceYears} years` : ""],
      ["City", x.city],
      ["Chat fee", x.chatRatePerMin ? `₹${x.chatRatePerMin}/min` : ""],
      ["Video fee", x.videoRatePerMin ? `₹${x.videoRatePerMin}/min` : ""],
      ["About", x.bio],
      ["User ID", r.uid],
    ];
    await sendEmail({
      to: TEAM_EMAILS,
      subject: `Application updated: ${x.name || r.uid}`,
      text: `${x.name || "An applicant"} sent the information you asked for. Review it in the admin console: https://vastutalks-admin.web.app\n\n${detailsText(rows)}`,
      html: `<p style="font:15px -apple-system,Segoe UI,Roboto,sans-serif">${escapeHtml(x.name || "An applicant")} sent the information you asked for. Review it in the <a href="https://vastutalks-admin.web.app">admin console</a>.</p>${detailsTable(rows)}`,
    });
  }
);
