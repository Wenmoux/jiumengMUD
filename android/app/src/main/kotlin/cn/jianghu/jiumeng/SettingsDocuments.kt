// [INPUT]: 用户选择的文档 URI、私有缓存中的配置卷和已校验的更新包。
// [OUTPUT]: 整卷导出结果、本机版本与 Android 系统安装确认。
// [POS]: 机枢原生文件边界。平台安装前核对包名、构建号与签名。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
package cn.jianghu.jiumeng

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import android.net.Uri
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

@Suppress("DEPRECATION")
internal class SettingsDocuments(private val activity: Activity) {
    private var export: Pair<MethodChannel.Result, File>? = null
    private val request = 2717

    private fun version(info: PackageInfo): Long = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "jiumeng/documents").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "installedBuild" -> result.success(version(activity.packageManager.getPackageInfo(activity.packageName, 0)))
                    "exportBackup" -> {
                        check(export == null) { "已有配置卷正在保存" }
                        val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                        val cache = activity.cacheDir.canonicalFile
                        require(file.parentFile?.parentFile == cache && file.parentFile?.name?.startsWith("backup-") == true && file.name == "jiumeng.jmbak" && file.isFile) { "无效的配置卷路径" }
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/octet-stream"
                            putExtra(Intent.EXTRA_TITLE, "旧梦配置.jmbak")
                        }
                        activity.startActivityForResult(intent, request)
                        export = result to file
                    }
                    "installUpdate" -> {
                        val build = requireNotNull(call.argument<Number>("build")).toLong()
                        val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                        require(file.parentFile == File(activity.cacheDir, "updates").canonicalFile && Regex("jiumeng-$build-[a-f0-9]{64}\\.apk").matches(file.name)) { "无效的安装包路径" }
                        val manager = activity.packageManager
                        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
                        val installed = manager.getPackageInfo(activity.packageName, flags)
                        val next = requireNotNull(manager.getPackageArchiveInfo(file.path, flags)) { "无法读取安装包" }
                        require(next.packageName == installed.packageName && version(next) == build && build > version(installed)) { "安装包名称或版本与清单不符" }
                        if (Build.VERSION.SDK_INT >= 28) {
                            val old = requireNotNull(installed.signingInfo).apkContentsSigners.toSet()
                            val info = requireNotNull(next.signingInfo)
                            val sameSigner = old == info.apkContentsSigners.toSet()
                            val rotated = old.size == 1 && !info.hasMultipleSigners() && info.signingCertificateHistory?.contains(old.single()) == true
                            require(sameSigner || rotated) { "安装包签名与当前应用不符" }
                        } else {
                            require(installed.signatures?.toSet() == next.signatures?.toSet() && !installed.signatures.isNullOrEmpty()) { "安装包签名与当前应用不符" }
                        }
                        if (Build.VERSION.SDK_INT >= 26 && !manager.canRequestPackageInstalls()) {
                            activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}")))
                            result.success(false)
                        } else {
                            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", file)
                            activity.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (failure: Exception) {
                result.error("document_operation", failure.localizedMessage ?: "系统文件操作失败", null)
            }
        }
    }

    fun finish(code: Int, status: Int, data: Intent?): Boolean {
        if (code != request) return false
        val (result, file) = export ?: return true
        export = null
        val uri = data?.data
        if (status != Activity.RESULT_OK || uri == null) {
            result.success(false)
            return true
        }
        Thread {
            val outcome = runCatching {
                requireNotNull(activity.contentResolver.openOutputStream(uri, "wt")) { "无法写入所选文档" }.use { output ->
                    file.inputStream().use { it.copyTo(output) }
                }
            }
            activity.runOnUiThread {
                outcome.fold({ result.success(true) }, { result.error("backup_write", it.localizedMessage, null) })
            }
        }.start()
        return true
    }
}
