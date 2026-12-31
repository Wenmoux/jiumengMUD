// [INPUT]: 用户启用保活后实际存续的连接数、系统通知和电源服务。
// [OUTPUT]: 低打扰常驻通知和随服务释放的 CPU 唤醒锁。
// [POS]: Android 前台服务；游戏连接与重连由 Dart 会话持有。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

package cn.jianghu.jiumeng

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class SessionService : Service() {
    private var lock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val sessions = intent?.getIntExtra("sessions", 0) ?: 0
        if (sessions <= 0) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        val channel = "game_sessions"
        val manager = getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(channel, "后台连接", NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        val open = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val status = builder.setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("旧梦泥巴 · 后台连接")
            .setContentText("正在维持 $sessions 个会话，点击返回江湖")
            .setOnlyAlertOnce(true).setOngoing(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            .build()
        startForeground(2717, status)
        if (lock == null) {
            lock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Jiumeng:LiveSessions").apply {
                    setReferenceCounted(false)
                    acquire()
                }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        lock?.let { if (it.isHeld) it.release() }
        lock = null
        @Suppress("DEPRECATION")
        stopForeground(true)
        super.onDestroy()
    }
}
