package com.vastutalks.app.ui.components

import android.media.AudioAttributes
import android.media.MediaDataSource
import android.media.MediaPlayer
import android.os.SystemClock
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import com.google.android.gms.tasks.Tasks
import com.google.firebase.auth.FirebaseAuth
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume

/**
 * Anayra's human-sounding voice, made on the server by the anayraVoice
 * Cloud Function (functions/voice.js). A reply is fetched a sentence or
 * two at a time, each piece while the one before it plays, so she starts
 * talking quickly. Use from the main thread.
 */
class NaturalVoice {
    private val main = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    /** Separate, so stopping her never waits for a download to finish. */
    private val io = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val oneAtATime = Mutex()
    private var queued by mutableIntStateOf(0)
    private var useDeviceUntil = 0L

    val isSpeaking: Boolean get() = queued > 0

    /** Speaks [text]; whatever can't be fetched goes to [fallback], which returns once it's been said. */
    fun speak(text: String, isHindi: Boolean, fallback: suspend (String) -> Unit) {
        main.launch {
            queued++
            try {
                oneAtATime.withLock { sayAll(speechPieces(text), if (isHindi) "hi" else "en", fallback) }
            } finally {
                queued--
            }
        }
    }

    fun stop() = main.coroutineContext.cancelChildren()

    fun release() {
        main.cancel()
        io.cancel()
    }

    private suspend fun sayAll(pieces: List<String>, lang: String, fallback: suspend (String) -> Unit) {
        if (pieces.isEmpty()) return
        // After a failure stay with the phone's voice for a while, rather
        // than making every reply wait and switching voices back and forth.
        if (SystemClock.elapsedRealtime() < useDeviceUntil) return fallback(pieces.joinToString(" "))
        var next: Deferred<ByteArray?>? = fetchLater(pieces[0], lang)
        for (i in pieces.indices) {
            val audio = withTimeoutOrNull(FETCH_TIMEOUT_MS) { next?.await() }
            if (audio == null) {
                useDeviceUntil = SystemClock.elapsedRealtime() + RETRY_AFTER_MS
                return fallback(pieces.drop(i).joinToString(" "))
            }
            next = pieces.getOrNull(i + 1)?.let { fetchLater(it, lang) }
            play(audio)
        }
    }

    private fun fetchLater(text: String, lang: String): Deferred<ByteArray?> = io.async {
        try {
            fetch(text, lang)
        } catch (e: Exception) {
            Log.w("AgentVoice", "Natural voice failed", e)
            null
        }
    }

    private fun fetch(text: String, lang: String): ByteArray {
        val started = SystemClock.elapsedRealtime()
        val user = FirebaseAuth.getInstance().currentUser ?: throw IllegalStateException("Not signed in")
        val token = Tasks.await(user.getIdToken(false), 8, TimeUnit.SECONDS).token
        val conn = (URL(ENDPOINT).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 5_000
            readTimeout = 10_000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("Authorization", "Bearer $token")
        }
        conn.outputStream.use { it.write(JSONObject().put("text", text).put("lang", lang).toString().toByteArray()) }
        val code = conn.responseCode
        if (code != 200) {
            conn.errorStream?.use { it.readBytes() }
            throw IllegalStateException("anayraVoice HTTP $code")
        }
        val audio = conn.inputStream.use { it.readBytes() }
        Log.d("AgentVoice", "Natural voice: ${text.length} chars in ${SystemClock.elapsedRealtime() - started} ms")
        return audio
    }

    /** Plays one MP3 and returns when it ends; cancelling cuts it off at once. */
    private suspend fun play(mp3: ByteArray) {
        val player = MediaPlayer()
        try {
            suspendCancellableCoroutine { done ->
                player.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                player.setOnPreparedListener { if (done.isActive) it.start() }
                player.setOnCompletionListener { if (done.isActive) done.resume(Unit) }
                player.setOnErrorListener { _, what, extra ->
                    Log.w("AgentVoice", "Playback error $what/$extra")
                    if (done.isActive) done.resume(Unit)
                    true
                }
                player.setDataSource(Mp3Source(mp3))
                player.prepareAsync()
            }
        } finally {
            player.release()
        }
    }

    private class Mp3Source(private val bytes: ByteArray) : MediaDataSource() {
        override fun getSize() = bytes.size.toLong()
        override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
            if (position >= bytes.size) return -1
            val count = minOf(size, bytes.size - position.toInt())
            bytes.copyInto(buffer, offset, position.toInt(), position.toInt() + count)
            return count
        }
        override fun close() {}
    }

    private companion object {
        const val ENDPOINT = "https://asia-south1-vastu-app-1075f.cloudfunctions.net/anayraVoice"
        const val FETCH_TIMEOUT_MS = 8_000L
        const val RETRY_AFTER_MS = 60_000L
    }
}

private val SENTENCE_END = Regex("(?<=[.!?।])\\s+|\\n+")

/** Splits a reply at sentence ends: a short first piece so she starts soon, longer ones after. */
internal fun speechPieces(text: String): List<String> {
    val pieces = mutableListOf<String>()
    val current = StringBuilder()
    for (sentence in text.split(SENTENCE_END).map { it.trim() }.filter { it.isNotEmpty() }) {
        if (current.isNotEmpty()) current.append(' ')
        current.append(sentence)
        if (current.length >= if (pieces.isEmpty()) 40 else 200) {
            pieces += current.toString()
            current.clear()
        }
    }
    if (current.isNotEmpty()) pieces += current.toString()
    return pieces
}
