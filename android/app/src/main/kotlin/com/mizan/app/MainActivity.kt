package com.mizan.app

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val DOWNLOADS_CHANNEL = "com.mizan.app/downloads"
        private const val UPDATER_CHANNEL = "com.mizan.app/updater"
        private const val WIDGET_CHANNEL = "com.mizan.app/widget"
    }

    private var widgetChannel: MethodChannel? = null
    private var pendingWidgetAction: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureWidgetAction(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = captureWidgetAction(intent)
        if (!action.isNullOrBlank()) {
            widgetChannel?.invokeMethod("onWidgetAction", action)
        }
    }

    private fun captureWidgetAction(intent: Intent?): String? {
        if (intent == null) return null
        val action = intent.getStringExtra(MizanHomeWidgetProvider.EXTRA_WIDGET_ACTION)
        if (action == "add_expense" || action == "add_income") {
            pendingWidgetAction = action
            intent.removeExtra(MizanHomeWidgetProvider.EXTRA_WIDGET_ACTION)
            return action
        }
        return null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DOWNLOADS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName")
                        val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                        if (bytes == null || fileName.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "bytes and fileName are required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val savedUri = saveFileToDownloads(bytes, fileName, mimeType)
                            result.success(savedUri)
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message ?: "Failed to save file", null)
                        }
                    }
                    "openContentUri" -> {
                        val uriStr = call.argument<String>("uri")
                        val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                        if (uriStr.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(Uri.parse(uriStr), mimeType)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> {
                        try {
                            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageInfo(
                                    packageName,
                                    PackageManager.PackageInfoFlags.of(0)
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageInfo(packageName, 0)
                            }
                            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pkgInfo.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                pkgInfo.versionCode.toLong()
                            }
                            result.success(
                                mapOf(
                                    "versionName" to (pkgInfo.versionName ?: "1.0.0"),
                                    "versionCode" to versionCode
                                )
                            )
                        } catch (e: Exception) {
                            result.error("VERSION_ERROR", e.message ?: "Unable to read version", null)
                        }
                    }
                    "canRequestPackageInstalls" -> {
                        val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(canInstall)
                    }
                    "openInstallPermissionSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message ?: "Unable to open settings", null)
                        }
                    }
                    "installApk" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "filePath is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val apkFile = File(filePath)
                            if (!apkFile.exists() || apkFile.length() <= 0L) {
                                result.error("FILE_NOT_FOUND", "APK file not found or empty", null)
                                return@setMethodCallHandler
                            }
                            val authority = "$packageName.mizan_update_provider"
                            val apkUri: Uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                                FileProvider.getUriForFile(this, authority, apkFile)
                            } else {
                                Uri.fromFile(apkFile)
                            }
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(apkUri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(installIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message ?: "Failed to launch installer", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL)
        widgetChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "updateWidgetData" -> {
                    try {
                        val prefs = getSharedPreferences(
                            MizanHomeWidgetProvider.PREFS_NAME,
                            Context.MODE_PRIVATE
                        )
                        val editor = prefs.edit()
                        call.argument<Boolean>("isAr")?.let {
                            editor.putBoolean(MizanHomeWidgetProvider.KEY_IS_AR, it)
                        }
                        call.argument<Boolean>("hideBalances")?.let {
                            editor.putBoolean(MizanHomeWidgetProvider.KEY_HIDE_BALANCES, it)
                        }
                        call.argument<String>("totalBalance")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_TOTAL_BALANCE, it)
                        }
                        call.argument<String>("monthlyLabel")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_MONTHLY_LABEL, it)
                        }
                        call.argument<String>("monthlyIncome")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_MONTHLY_INCOME, it)
                        }
                        call.argument<String>("monthlyExpenses")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_MONTHLY_EXPENSES, it)
                        }
                        call.argument<String>("yearlyLabel")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_YEARLY_LABEL, it)
                        }
                        call.argument<String>("yearlyIncome")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_YEARLY_INCOME, it)
                        }
                        call.argument<String>("yearlyExpenses")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_YEARLY_EXPENSES, it)
                        }
                        call.argument<String>("allLabel")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_ALL_LABEL, it)
                        }
                        call.argument<String>("allIncome")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_ALL_INCOME, it)
                        }
                        call.argument<String>("allExpenses")?.let {
                            editor.putString(MizanHomeWidgetProvider.KEY_ALL_EXPENSES, it)
                        }
                        editor.apply()
                        MizanHomeWidgetProvider.updateAllWidgets(applicationContext)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WIDGET_UPDATE_ERROR", e.message ?: "Failed to update widget", null)
                    }
                }
                "setWidgetPeriod" -> {
                    val period = call.argument<String>("period") ?: "monthly"
                    val prefs = getSharedPreferences(
                        MizanHomeWidgetProvider.PREFS_NAME,
                        Context.MODE_PRIVATE
                    )
                    prefs.edit().putString(MizanHomeWidgetProvider.KEY_PERIOD_MODE, period).apply()
                    MizanHomeWidgetProvider.updateAllWidgets(applicationContext)
                    result.success(true)
                }
                "getWidgetPeriod" -> {
                    val prefs = getSharedPreferences(
                        MizanHomeWidgetProvider.PREFS_NAME,
                        Context.MODE_PRIVATE
                    )
                    result.success(prefs.getString(MizanHomeWidgetProvider.KEY_PERIOD_MODE, "monthly"))
                }
                "consumePendingAction" -> {
                    val action = pendingWidgetAction
                    pendingWidgetAction = null
                    result.success(action)
                }
                "canPinWidget" -> {
                    val supported = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val manager = AppWidgetManager.getInstance(applicationContext)
                        manager.isRequestPinAppWidgetSupported
                    } else {
                        false
                    }
                    result.success(supported)
                }
                "requestPinWidget" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val manager = AppWidgetManager.getInstance(applicationContext)
                            val provider = ComponentName(
                                applicationContext,
                                MizanHomeWidgetProvider::class.java
                            )
                            if (manager.isRequestPinAppWidgetSupported) {
                                val ok = manager.requestPinAppWidget(provider, null, null)
                                result.success(ok)
                                return@setMethodCallHandler
                            }
                        }
                        result.success(false)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun saveFileToDownloads(bytes: ByteArray, fileName: String, mimeType: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/Mizan")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Unable to create download entry in MediaStore")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                } ?: throw IllegalStateException("Unable to open output stream for download")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                return uri.toString()
            } catch (e: Exception) {
                try {
                    resolver.delete(uri, null, null)
                } catch (_: Exception) {
                }
                throw e
            }
        } else {
            val baseDir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir
            val mizanDir = File(baseDir, "Mizan")
            if (!mizanDir.exists()) mizanDir.mkdirs()
            val outFile = File(mizanDir, fileName)
            FileOutputStream(outFile).use { out ->
                out.write(bytes)
                out.flush()
            }
            return outFile.absolutePath
        }
    }
}
