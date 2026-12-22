/**
 * openaiProxy: Anayra's requests to OpenAI go through here, so the OpenAI
 * key never ships inside the Android or iOS app.
 *
 * The apps POST to  .../openaiProxy/v1/<endpoint>  with the signed-in
 * user's Firebase ID token as "Authorization: Bearer <token>" and the same
 * body they would send to OpenAI. This checks the token, allows only the
 * three endpoints and the models Anayra uses, adds the key and passes
 * OpenAI's answer straight back.
 *
 * The key lives only in Secret Manager. Set or rotate it (no app update
 * needed) with:
 *   firebase functions:secrets:set OPENAI_API_KEY
 * then redeploy this function.
 */
const { onRequest } = require("firebase-functions/v2/https");
const { defineSecret } = require("firebase-functions/params");
const logger = require("firebase-functions/logger");
const admin = require("firebase-admin");

const OPENAI_API_KEY = defineSecret("OPENAI_API_KEY");

const ENDPOINTS = new Set(["/v1/chat/completions", "/v1/audio/transcriptions", "/v1/responses"]);
/** Keep in step with the models in VastuAgent.kt and VastuAgent.swift. */
const MODELS = new Set(["gpt-4o-mini", "gpt-4.1", "gpt-4.1-mini", "gpt-4o-mini-transcribe", "whisper-1"]);

/** The model a request asks for: from JSON, or from the "model" part of a multipart upload. */
function requestedModel(req) {
  const type = req.get("Content-Type") || "";
  const raw = req.rawBody || Buffer.alloc(0);
  if (type.startsWith("application/json")) {
    try {
      return JSON.parse(raw.toString("utf8")).model;
    } catch (e) {
      return undefined;
    }
  }
  if (type.startsWith("multipart/form-data")) {
    const head = raw.subarray(0, 4096).toString("latin1");
    const match = head.match(/name="model"\r\n\r\n([^\r\n]+)/);
    return match ? match[1].trim() : undefined;
  }
  return undefined;
}

exports.openaiProxy = onRequest(
  { secrets: [OPENAI_API_KEY], timeoutSeconds: 120, memory: "512MiB", maxInstances: 20, concurrency: 40 },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).json({ error: "POST only" });
      return;
    }
    if (!ENDPOINTS.has(req.path)) {
      res.status(404).json({ error: "Unknown endpoint" });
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
    const model = requestedModel(req);
    if (!MODELS.has(model)) {
      logger.warn("openaiProxy: model not allowed", { uid, model, path: req.path });
      res.status(400).json({ error: "Model not allowed" });
      return;
    }

    try {
      const upstream = await fetch("https://api.openai.com" + req.path, {
        method: "POST",
        headers: {
          "Content-Type": req.get("Content-Type"),
          "Authorization": `Bearer ${OPENAI_API_KEY.value()}`,
        },
        body: req.rawBody,
      });
      const body = Buffer.from(await upstream.arrayBuffer());
      if (!upstream.ok) logger.warn("openaiProxy: OpenAI error", { uid, model, status: upstream.status, body: body.toString("utf8").slice(0, 300) });
      res.status(upstream.status).set("Content-Type", upstream.headers.get("content-type") || "application/json").send(body);
    } catch (e) {
      logger.error("openaiProxy: request failed", { uid, model, error: String(e) });
      res.status(502).json({ error: "Couldn't reach OpenAI" });
    }
  }
);
