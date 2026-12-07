package com.tgfn.scratch

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * Dịch vụ nền giống TermuxService: giữ tiến trình sống khi app ở nền và hiện thông báo thường trực
 * "Scratch / N sessions" kèm hai nút: Exit và Acquire wakelock / Release wakelock.
 * Wake lock = PARTIAL_WAKE_LOCK (CPU không ngủ) + WifiLock, như Termux. Các phiên terminal vẫn nằm trong [MainActivity];
 * activity báo số phiên qua [update] mỗi khi mở/đóng tab.
 */
class ScratchService : Service() {

    private var sessions = 0
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        createChannel()
        // Phải gọi startForeground sớm (trong 5 giây sau startForegroundService).
        startForeground(NOTIFICATION_ID, buildNotification())
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_UPDATE -> {
                sessions = intent.getIntExtra(EXTRA_SESSIONS, sessions)
                refresh()
            }
            ACTION_WAKELOCK_ACQUIRE -> { acquireWakeLock(); refresh() }
            ACTION_WAKELOCK_RELEASE -> { releaseWakeLock(); refresh() }
            ACTION_EXIT -> exitAll()
            else -> refresh()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        releaseWakeLock()
        isRunning = false
        super.onDestroy()
    }

    // ---------------- wake lock ----------------

    @Suppress("DEPRECATION") // WIFI_MODE_FULL_HIGH_PERF bị đánh dấu cũ từ API 29 nhưng vẫn dùng được, như Termux
    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Scratch:service-wakelock").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (e: Exception) {
            Log.e(TAG, "không lấy được wake lock", e)
        }
        try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            wifiLock = wm.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "Scratch:service-wifilock").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (e: Exception) {
            // Thiết bị không có Wi-Fi hoặc thiếu quyền: wake lock CPU vẫn có tác dụng.
            Log.w(TAG, "không lấy được wifi lock", e)
        }
    }

    private fun releaseWakeLock() {
        try { wakeLock?.let { if (it.isHeld) it.release() } } catch (e: Exception) { Log.w(TAG, "release wake lock", e) }
        wakeLock = null
        try { wifiLock?.let { if (it.isHeld) it.release() } } catch (e: Exception) { Log.w(TAG, "release wifi lock", e) }
        wifiLock = null
    }

    // ---------------- thông báo ----------------

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(CHANNEL_ID, "Scratch", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Thông báo thường trực của các phiên terminal Scratch"
            setShowBadge(false)
        }
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(channel)
    }

    /** startForeground nhiều lần chỉ cập nhật thông báo, và luôn thoả yêu cầu của startForegroundService. */
    private fun refresh() {
        startForeground(NOTIFICATION_ID, buildNotification())
    }

    private fun servicePending(action: String, requestCode: Int): PendingIntent =
        PendingIntent.getService(
            this, requestCode,
            Intent(this, ScratchService::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    private fun buildNotification(): Notification {
        val held = wakeLock?.isHeld == true
        val sessionsText = if (sessions == 1) "1 session" else "$sessions sessions"
        val text = if (held) "$sessionsText (wake lock held)" else sessionsText

        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Scratch")
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_service_notification)
            .setColor(0xFF1F6FEB.toInt())
            .setContentIntent(open)
            .setOngoing(true)
            .setShowWhen(false)
            .setOnlyAlertOnce(true)
            // Giữ wake lock thì nâng độ ưu tiên (chỉ có tác dụng trước Android 8; từ 8 trở lên kênh thông báo quyết định).
            .setPriority(if (held) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            // Icon của nút chỉ hiển thị trên Android 6 trở xuống; từ Android 7 hệ thống bỏ qua, chỉ còn chữ.
            .addAction(android.R.drawable.ic_delete, "Exit", servicePending(ACTION_EXIT, 1))
            .addAction(
                if (held) android.R.drawable.ic_lock_idle_lock else android.R.drawable.ic_lock_lock,
                if (held) "Release wakelock" else "Acquire wakelock",
                servicePending(if (held) ACTION_WAKELOCK_RELEASE else ACTION_WAKELOCK_ACQUIRE, 2)
            )
            .build()
    }

    // ---------------- thoát ----------------

    private fun exitAll() {
        releaseWakeLock()
        // Kết thúc mọi shell (kể cả khi app đã bị vuốt khỏi gần đây và chỉ còn dịch vụ), rồi đóng giao diện nếu đang mở.
        SessionStore.killAll()
        exitHandler?.invoke()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    companion object {
        private const val TAG = "scratch-service"
        private const val CHANNEL_ID = "scratch_notification_channel"
        private const val NOTIFICATION_ID = 1337

        const val ACTION_UPDATE = "com.tgfn.scratch.action.UPDATE"
        const val ACTION_EXIT = "com.tgfn.scratch.action.EXIT"
        const val ACTION_WAKELOCK_ACQUIRE = "com.tgfn.scratch.action.WAKELOCK_ACQUIRE"
        const val ACTION_WAKELOCK_RELEASE = "com.tgfn.scratch.action.WAKELOCK_RELEASE"
        private const val EXTRA_SESSIONS = "sessions"

        /** Dịch vụ nền đang chạy (giữ tiến trình sống); MainActivity dựa vào đây để quyết định giữ hay đóng các phiên. */
        @Volatile var isRunning = false
            private set

        /** Do MainActivity đặt khi đang chạy (gọi trên luồng chính) và xoá trong onDestroy. */
        @Volatile var exitHandler: (() -> Unit)? = null

        /** Bật dịch vụ nền (nếu chưa chạy) và báo số phiên hiện có. Gọi lúc app đang ở tiền cảnh. */
        fun update(context: Context, sessions: Int) {
            val intent = Intent(context, ScratchService::class.java)
                .setAction(ACTION_UPDATE)
                .putExtra(EXTRA_SESSIONS, sessions)
            try {
                ContextCompat.startForegroundService(context, intent)
            } catch (e: Exception) {
                Log.w(TAG, "không khởi động được dịch vụ nền", e)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, ScratchService::class.java))
        }
    }
}
