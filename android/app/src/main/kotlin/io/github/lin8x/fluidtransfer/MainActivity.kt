package io.github.lin8x.fluidtransfer

import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.provider.DocumentsContract
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The few Android things Flutter can't do by itself: free space, media scan, multicast, settings screens. */
class MainActivity : FlutterActivity() {
    private var multicast: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fluidtransfer/system").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "freeSpace" -> result.success(StatFs(call.argument<String>("path")!!).availableBytes)
                    "scan" -> {
                        val paths = call.argument<List<String>>("paths")!!.toTypedArray()
                        MediaScannerConnection.scanFile(applicationContext, paths, null, null)
                        result.success(null)
                    }
                    "multicastLock" -> {
                        val on = call.argument<Boolean>("on") == true
                        if (on && multicast == null) {
                            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                            multicast = wifi.createMulticastLock("fluidtransfer").apply { setReferenceCounted(false); acquire() }
                        } else if (!on) {
                            multicast?.release()
                            multicast = null
                        }
                        result.success(null)
                    }
                    "hasAllFiles" -> result.success(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) Environment.isExternalStorageManager() else true
                    )
                    "openAllFiles" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            try {
                                startActivity(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName")))
                            } catch (e: Exception) {
                                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
                            }
                        }
                        result.success(null)
                    }
                    "openWifi" -> {
                        startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                        result.success(null)
                    }
                    "deviceName" -> {
                        val name = Settings.Global.getString(contentResolver, "device_name")
                        result.success(if (name.isNullOrBlank()) "${Build.MANUFACTURER} ${Build.MODEL}".trim() else name)
                    }
                    "openFolder" -> {
                        val rel = call.argument<String>("path")!!.removePrefix(Environment.getExternalStorageDirectory().path).trimStart('/')
                        val uri = DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:$rel")
                        val i = Intent(Intent.ACTION_VIEW).setDataAndType(uri, DocumentsContract.Document.MIME_TYPE_DIR).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        try { startActivity(i) } catch (e: Exception) { startActivity(Intent(Intent.ACTION_VIEW).setType("*/*")) }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("failed", e.message, null)
            }
        }
    }

    override fun onDestroy() {
        multicast?.release()
        multicast = null
        super.onDestroy()
    }
}
