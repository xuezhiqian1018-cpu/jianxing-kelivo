package com.psyche.kelivo

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** 简星：把下载好的安装包交给系统安装器。 */
class ApkInstallerChannel(private val activity: MainActivity) :
    MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "jianxing.installer"
        const val AUTHORITY_SUFFIX = ".apkfiles"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canInstall" -> result.success(canInstall())
            "apkPath" -> result.success(activity.applicationInfo.sourceDir)
            "openInstallSettings" -> {
                openInstallSettings()
                result.success(true)
            }
            "installApk" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("bad_path", "缺少安装包路径", null)
                    return
                }
                try {
                    install(path)
                    result.success(true)
                } catch (error: Throwable) {
                    result.error("install_failed", error.message ?: error.toString(), null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun canInstall(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            activity.packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    private fun openInstallSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${activity.packageName}")
        )
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            activity.startActivity(intent)
        } catch (_: Throwable) {
            // 个别系统没有这个设置页，忽略即可。
        }
    }

    private fun install(path: String) {
        val file = File(path)
        if (!file.exists()) throw IllegalStateException("安装包不存在")
        val uri = FileProvider.getUriForFile(
            activity,
            activity.packageName + AUTHORITY_SUFFIX,
            file
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(intent)
    }
}
