package com.manzinifamily.manzini

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.net.Uri
import android.provider.Settings
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val prefs by lazy { getSharedPreferences("family_push", MODE_PRIVATE) }
    private var channel: MethodChannel? = null
    private var permissionRequest: Pair<String, MethodChannel.Result>? = null

    private fun notificationsAllowed(): Boolean {
        val manager = getSystemService(NotificationManager::class.java)
        return manager.areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < 26 ||
                manager.getNotificationChannel(FamilyMessagingService.CHANNEL)?.importance !=
                    NotificationManager.IMPORTANCE_NONE)
    }

    private fun openNotificationSettings() {
        val target = if (Build.VERSION.SDK_INT >= 26) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
        startActivity(target)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "manzini/family_push")
        channel?.setMethodCallHandler { call, result ->
            val configured = FirebaseApp.getApps(this).isNotEmpty()
            when (call.method) {
                "available" -> result.success(configured)
                "alertsAllowed" -> result.success(notificationsAllowed())
                "token" -> if (configured && notificationsAllowed() &&
                    prefs.getString("owner", null) == call.arguments) {
                    token(result)
                } else {
                    result.success(null)
                }
                "enable" -> {
                    val owner = call.arguments as? String
                    if (!configured || owner == null) {
                        result.error("unavailable", "Device notifications are unavailable.", null)
                    } else if (permissionRequest != null) {
                        result.error("pending", "A permission request is already open.", null)
                    } else if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        val permission = Manifest.permission.POST_NOTIFICATIONS
                        if (prefs.getBoolean("permissionAsked", false) &&
                            !shouldShowRequestPermissionRationale(permission)
                        ) {
                            openNotificationSettings()
                            result.success(null)
                        } else {
                            prefs.edit().putBoolean("permissionAsked", true).apply()
                            permissionRequest = owner to result
                            requestPermissions(arrayOf(permission), 4901)
                        }
                    } else if (!notificationsAllowed()) {
                        openNotificationSettings()
                        result.success(null)
                    } else {
                        enable(owner, result)
                    }
                }
                "disable" -> {
                    prefs.edit().remove("owner").apply()
                    if (configured) {
                        val messaging = FirebaseMessaging.getInstance()
                        messaging.isAutoInitEnabled = false
                        messaging.deleteToken()
                    }
                    result.success(null)
                }
                "openWebApp" -> {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://manzini-family.vercel.app/")))
                    result.success(null)
                }
                "takeNotification" -> result.success(takeNotification(intent))
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code != 4901) return
        val pending = permissionRequest ?: return
        permissionRequest = null
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            enable(pending.first, pending.second)
        } else {
            pending.second.success(null)
        }
    }

    private fun enable(owner: String, result: MethodChannel.Result) {
        FamilyMessagingService.ensureChannel(this)
        val messaging = FirebaseMessaging.getInstance()
        messaging.isAutoInitEnabled = true
        messaging.token.addOnSuccessListener { value ->
            prefs.edit().putString("owner", owner).apply()
            result.success(value)
        }.addOnFailureListener {
            messaging.isAutoInitEnabled = false
            result.error("token", "Could not register this device.", null)
        }
    }

    private fun token(result: MethodChannel.Result) {
        FirebaseMessaging.getInstance().token.addOnSuccessListener { result.success(it) }
            .addOnFailureListener { result.error("token", "Could not register this device.", null) }
    }

    private fun takeNotification(source: Intent): Map<String, String>? {
        val kind = source.getStringExtra("family_kind") ?: return null
        val destination = mutableMapOf("open" to kind)
        for (field in listOf("peer", "photo")) {
            source.getStringExtra("family_$field")?.let { destination[field] = it }
            source.removeExtra("family_$field")
        }
        source.removeExtra("family_kind")
        return destination
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // Leave the destination on the Intent until Flutter consumes it.
        channel?.invokeMethod("notificationOpened", null)
    }
}
