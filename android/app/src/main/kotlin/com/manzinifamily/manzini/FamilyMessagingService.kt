package com.manzinifamily.manzini

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

class FamilyMessagingService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        if (!getSharedPreferences("family_push", MODE_PRIVATE).contains("owner")) return
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val data = message.data
        val kind = data["kind"] ?: return
        if (kind !in setOf("chats", "gallery", "comments", "calendar", "updates")) return
        val body = data["body"] ?: return
        val notificationId = "${kind}:${data["id"]}".hashCode()
        val open = when {
            kind == "comments" || data["updateKind"] == "like" -> "gallery"
            data["updateKind"] == "event" -> "calendar"
            else -> kind
        }
        val destination = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("family_kind", open)
            .putExtra("family_peer", data["peer"])
            .putExtra("family_photo", data["photo"])
        val pending = PendingIntent.getActivity(this, notificationId, destination,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        ensureChannel(this)
        val notification = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
            else oldBuilder()
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(notificationId, notification
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(data["title"] ?: "Manzini Family")
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(pending)
            .setAutoCancel(true)
            .build())
    }

    @Suppress("DEPRECATION")
    private fun oldBuilder() = Notification.Builder(this)

    companion object {
        private const val CHANNEL = "family_activity"
        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < 26) return
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel(CHANNEL,
                "Family activity", NotificationManager.IMPORTANCE_DEFAULT))
        }
    }
}
