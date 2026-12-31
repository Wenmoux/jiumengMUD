// [INPUT]: Flutter 的会话状态、文件请求及用户对系统权限的选择。
// [OUTPUT]: 前台连接服务、电池豁免、画中画及地图等 JSON 系统导出。
// [POS]: Android 宿主；授权与安装确认交由系统界面。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

package cn.jianghu.jiumeng

import android.app.Activity
import android.app.NotificationManager
import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val documents by lazy { SettingsDocuments(this) }
    private var windowChannel: MethodChannel? = null
    private var notificationRequest: MethodChannel.Result? = null
    private val exportRequest = 2716
    private var pending: Pair<MethodChannel.Result, ByteArray>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        documents.register(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        windowChannel = MethodChannel(messenger, "jiumeng/window").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "enterPip") result.notImplemented()
                else if (Build.VERSION.SDK_INT < 26 || !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) result.success(false)
                else try {
                    result.success(enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build()))
                } catch (e: RuntimeException) { result.error("pip_failed", e.localizedMessage, null) }
            }
        }
        MethodChannel(messenger, "jiumeng/background").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "sessions" -> {
                        val count = call.arguments as? Int ?: throw IllegalArgumentException("需要连接数")
                        require(count >= 0) { "连接数必须非负" }
                        val intent = Intent(this, SessionService::class.java).putExtra("sessions", count)
                        if (count == 0) stopService(intent)
                        else if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                        result.success(null)
                    }
                    "status" -> result.success(mapOf(
                        "exempt" to getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
                        "notifications" to (Build.VERSION.SDK_INT < 24 || getSystemService(NotificationManager::class.java).areNotificationsEnabled())
                    ))
                    "requestNotifications" -> {
                        if (Build.VERSION.SDK_INT < 33 || checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) result.success(true)
                        else if (notificationRequest != null) result.error("pending", "通知授权正在进行", null)
                        else {
                            notificationRequest = result
                            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 2718)
                        }
                    }
                    "batterySettings" -> {
                        val exempt = getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName)
                        val list = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                        val request = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))
                        try { startActivity(if (exempt) list else request) }
                        catch (_: android.content.ActivityNotFoundException) { startActivity(list) }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: RuntimeException) { result.error("background_failed", e.localizedMessage, null) }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jiumeng/automation").setMethodCallHandler { call, result ->
            if (call.method == "exportMapPackage") {
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                val limit = when (name) {
                    "旧梦泥巴-地图.json", "旧梦泥巴-地图.json.gz", "jiumeng-map.json", "jiumeng-map.json.gz" -> 8 * 1024 * 1024
                    else -> 0
                }
                if (limit == 0 || bytes == null || bytes.isEmpty() || bytes.size > limit || pending != null) {
                    result.error("invalid_export", "地图包无效、过大或已有导出正在进行", null)
                    return@setMethodCallHandler
                }
                pending = result to bytes
                val compressed = name?.endsWith(".gz") == true
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = if (compressed) "application/gzip" else "application/json"
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                try {
                    startActivityForResult(intent, exportRequest)
                } catch (_: Exception) {
                    pending = null
                    result.error("open_failed", "无法打开系统文件保存窗口", null)
                }
                return@setMethodCallHandler
            }
            if (call.method != "exportJson") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val name = call.argument<String>("name")
            val bytes = call.argument<String>("text")?.toByteArray(Charsets.UTF_8)
            val limit = when (name) {
                "旧梦泥巴-地图.json", "jiumeng-map.json" -> 8 * 1024 * 1024
                "ansi-groups.json" -> 16 * 1024 * 1024
                "旧梦泥巴-别名.json", "旧梦泥巴-机器人.json", "旧梦泥巴-触发器.json",
                "旧梦泥巴-回放.json", "channels.json", "ng-robots.json", "ng-triggers.json" -> 3_200_000
                else -> 0
            }
            if (limit == 0 || bytes == null || bytes.size > limit || pending != null) {
                result.error("invalid_export", "文件过大或已有导出正在进行", null)
                return@setMethodCallHandler
            }
            pending = result to bytes
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "application/json"
                putExtra(Intent.EXTRA_TITLE, name)
            }
            try {
                startActivityForResult(intent, exportRequest)
            } catch (_: Exception) {
                pending = null
                result.error("open_failed", "无法打开系统文件保存窗口", null)
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (documents.finish(requestCode, resultCode, data)) return
        if (requestCode != exportRequest) return
        val (result, bytes) = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(false)
            return
        }
        Thread {
            val saved = runCatching {
                val stream = contentResolver.openOutputStream(uri, "wt") ?: error("Missing output stream")
                stream.use { it.write(bytes) }
            }.isSuccess
            runOnUiThread {
                if (saved) result.success(true) else result.error("write_failed", "无法写入所选文件", null)
            }
        }.start()
    }

    override fun onPictureInPictureModeChanged(inPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(inPictureInPictureMode, newConfig)
        windowChannel?.invokeMethod("pipChanged", inPictureInPictureMode)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 2718) {
            notificationRequest?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            notificationRequest = null
        }
    }

    override fun onDestroy() {
        notificationRequest?.error("activity_closed", "授权窗口已关闭", null)
        notificationRequest = null
        if (isFinishing) stopService(Intent(this, SessionService::class.java))
        super.onDestroy()
    }
}
