/**
 * anayraVoice: turns one piece of Anayra's reply into speech with a natural
 * Google Cloud voice (Chirp 3 HD), a woman's voice in Indian English or Hindi.
 *
 * The app POSTs {"text": "...", "lang": "en" | "hi"} with the signed-in
 * user's Firebase ID token as "Authorization: Bearer <token>" and gets an
 * MP3 back. There is no key: the function's own service account is used, so
 * the Cloud Text-to-Speech API must be enabled on the project.
 *
 * To change how she sounds, edit VOICE or RATE and redeploy; no app update.
 */
const { onRequest } = require("firebase-functions/v2/https");
const logger = require("firebase-functions/logger");
const admin = require("firebase-admin");
const { GoogleAuth } = require("google-auth-library");

const VOICE = "Aoede";
const RATE = 1.0;
const LOCALES = { en: "en-IN", hi: "hi-IN" };
/** Google accepts 5000 bytes a request; a Hindi letter is 3 bytes. */
const MAX_BYTES = 4800;

const auth = new GoogleAuth({ scopes: ["https://www.googleapis.com/auth/cloud-platform"] });

// Mumbai, close to the callers: every sentence she speaks waits on this.
exports.anayraVoice = onRequest(
  { region: "asia-south1", timeoutSeconds: 30, memory: "256MiB", maxInstances: 20, concurrency: 40 },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).json({ error: "POST only" });
      return;
    }
    const token = (req.get("Authorization") || "").match(/^Bearer (.+)$/)?.[1];
    let uid;
    try {
      uid = (await admin.auth().verifyIdToken(token || "")).uid;
    } catch (e) {
      res.status(401).json({ error: "Sign in to talk to Anayra" });
      return;
    }
    const text = typeof req.body?.text === "string" ? req.body.text.trim() : "";
    const locale = Object.hasOwn(LOCALES, req.body?.lang) ? LOCALES[req.body.lang] : null;
    if (!text || !locale || Buffer.byteLength(text) > MAX_BYTES) {
      res.status(400).json({ error: "Bad text or language" });
      return;
    }

    try {
      const client = await auth.getClient();
      const { data } = await client.request({
        url: "https://texttospeech.googleapis.com/v1/text:synthesize",
        method: "POST",
        data: {
          input: { text },
          voice: { languageCode: locale, name: `${locale}-Chirp3-HD-${VOICE}` },
          audioConfig: { audioEncoding: "MP3", speakingRate: RATE },
        },
        timeout: 15000,
      });
      res.set("Content-Type", "audio/mpeg").send(Buffer.from(data.audioContent, "base64"));
    } catch (e) {
      logger.error("anayraVoice: synthesis failed", { uid, locale, status: e.response?.status, error: String(e.message || e).slice(0, 300) });
      res.status(502).json({ error: "Couldn't make speech" });
    }
  }
);
