package com.example.update_checker

import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val packageChannel = "com.example.update_checker/package_manager"
    private val installerChannel = "com.example.update_checker/installer"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, packageChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPackageVersion" -> {
                        val pkg = call.argument<String>("packageName")
                        if (pkg == null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        try {
                            @Suppress("DEPRECATION")
                            val info = packageManager.getPackageInfo(pkg, 0)
                            result.success(info.versionName)
                        } catch (e: PackageManager.NameNotFoundException) {
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("ERR", e.message, null)
                        }
                    }
                    "isPackageInstalled" -> {
                        val pkg = call.argument<String>("packageName")
                        if (pkg == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            @Suppress("DEPRECATION")
                            packageManager.getPackageInfo(pkg, 0)
                            result.success(true)
                        } catch (e: PackageManager.NameNotFoundException) {
                            result.success(false)
                        } catch (e: Exception) {
                            result.error("ERR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, installerChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("filePath")
                        if (path == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val file = File(path)
                            if (!file.exists()) {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("ERR", e.message, null)
                        }
                    }
                    "openDirectory" -> {
                        // Android 没有通用的「打开某目录」接口，直接返回 false。
                        // 前端已按「打开目录失败时提示用户去文件管理器手动找」处理。
                        result.success(false)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
