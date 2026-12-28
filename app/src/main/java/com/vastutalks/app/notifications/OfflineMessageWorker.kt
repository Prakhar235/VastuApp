package com.vastutalks.app.notifications

import android.Manifest
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Source
import com.vastutalks.app.MESSAGES_CHANNEL_ID
import com.vastutalks.app.MainActivity
import com.vastutalks.app.R
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeout
import java.util.concurrent.TimeUnit

/**
 * Delivers a chat message written while offline. Firestore already keeps the
 * message on the phone; this runs as soon as there's internet again, even if
 * the app has been closed, so Firestore gets to send it. It then tells the
 * user they're back online (inside the app, BackOnlineNotice does that).
 */
class OfflineMessageWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        val uid = inputData.getString(KEY_UID) ?: return Result.failure()
        val chatId = inputData.getString(KEY_CHAT_ID) ?: return Result.failure()
        val messageId = inputData.getString(KEY_MESSAGE_ID) ?: return Result.failure()
        val otherName = inputData.getString(KEY_OTHER_NAME).orEmpty().ifBlank { "your chat" }
        // Signed out or another account: Firestore keeps the message until its sender signs in again.
        if (FirebaseAuth.getInstance().currentUser?.uid != uid) return Result.success()

        val delivered = try {
            withTimeout(60_000) {
                val firestore = FirebaseFirestore.getInstance()
                firestore.waitForPendingWrites().await()
                // Finished doesn't mean accepted (they may have blocked the sender), so check it's there.
                firestore.collection("chats").document(chatId).collection("messages").document(messageId)
                    .get(Source.SERVER).await().exists()
            }
        } catch (e: Exception) {
            if (e is CancellationException && isStopped) throw e
            Log.w("OfflineMessage", "Couldn't send yet", e)
            return if (runAttemptCount < MAX_RETRIES) Result.retry() else Result.failure()
        }
        if (!MainActivity.isVisible) notifyBackOnline(chatId, chatId.split("_").firstOrNull { it != uid }.orEmpty(), otherName, delivered)
        return Result.success()
    }

    private fun notifyBackOnline(chatId: String, otherUid: String, otherName: String, delivered: Boolean) {
        val context = applicationContext
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val key = (if (delivered) "sent:" else "unsent:") + chatId
        val open = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
            putExtra(MainActivity.EXTRA_OPEN_CHAT_UID, otherUid)
            putExtra(MainActivity.EXTRA_OPEN_CHAT_NAME, inputData.getString(KEY_OTHER_NAME).orEmpty())
        }
        val text = if (delivered) "What you wrote to $otherName while offline has been sent."
        else "A message you wrote to $otherName while offline couldn't be delivered."
        val notification = NotificationCompat.Builder(context, MESSAGES_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("You're back online")
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(
                PendingIntent.getActivity(context, key.hashCode(), open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            )
            // One per chat, however many messages were waiting.
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .build()
        NotificationManagerCompat.from(context).notify(key.hashCode(), notification)
    }

    companion object {
        private const val KEY_UID = "uid"
        private const val KEY_CHAT_ID = "chatId"
        private const val KEY_MESSAGE_ID = "messageId"
        private const val KEY_OTHER_NAME = "otherName"
        private const val MAX_RETRIES = 10

        fun schedule(context: Context, uid: String, chatId: String, messageId: String, otherName: String) {
            val request = OneTimeWorkRequestBuilder<OfflineMessageWorker>()
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.SECONDS)
                .setInputData(workDataOf(KEY_UID to uid, KEY_CHAT_ID to chatId, KEY_MESSAGE_ID to messageId, KEY_OTHER_NAME to otherName))
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork("offline_message_$messageId", ExistingWorkPolicy.KEEP, request)
        }
    }
}
