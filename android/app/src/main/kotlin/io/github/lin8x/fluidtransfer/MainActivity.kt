package io.github.lin8x.fluidtransfer

import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.os.StatFs
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** The few Android things Flutter can't do by itself: free space, media scan, multicast, settings screens. */
class MainActivity : FlutterActivity() {
    private var multicast: WifiManager.MulticastLock? = null
    private var shell: MethodChannel? = null
    private var hidden: HiddenFolders? = null

    /** The same, from newer Androids, which also tell when a USB drive is ready. */
    private val volumeWatch: Any? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) object : StorageManager.StorageVolumeCallback() {
        override fun onStateChanged(volume: android.os.storage.StorageVolume) {
            shell?.invokeMethod("devicesChanged", null)
        }
    } else null

    /** An SD card or USB stick came or went. */
    private val media = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            shell?.invokeMethod("devicesChanged", null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shell = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fluidtransfer/shell").apply { setMethodCallHandler(::onShell) }
        hidden = HiddenFolders(this, flutterEngine.dartExecutor.binaryMessenger)
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_MEDIA_MOUNTED)
            addAction(Intent.ACTION_MEDIA_UNMOUNTED)
            addAction(Intent.ACTION_MEDIA_EJECT)
            addAction(Intent.ACTION_MEDIA_BAD_REMOVAL)
            addAction(Intent.ACTION_MEDIA_REMOVED)
            addDataScheme("file")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) registerReceiver(media, filter, Context.RECEIVER_EXPORTED)
        else registerReceiver(media, filter)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            (getSystemService(Context.STORAGE_SERVICE) as StorageManager).registerStorageVolumeCallback(mainExecutor, volumeWatch as StorageManager.StorageVolumeCallback)
        }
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
                    // Every user of the phone has their own: /storage/emulated/0 is only the owner's.
                    "storageRoot" -> result.success(Environment.getExternalStorageDirectory().path)
                    // This app's own folder on shared storage: Android always lets it in.
                    "ownFolder" -> result.success(File(getExternalFilesDir(null) ?: filesDir, "My files").apply { mkdirs() }.path)
                    "appSettings" -> {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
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

    private fun <T> pdf(call: MethodCall, use: (PdfRenderer) -> T): T =
        ParcelFileDescriptor.open(File(call.argument<String>("path")!!), ParcelFileDescriptor.MODE_READ_ONLY).use { fd -> PdfRenderer(fd).use(use) }

    /** Runs [work] on a thread of its own. What goes wrong there becomes an error in Dart. */
    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        Thread {
            try {
                val x = work()
                runOnUiThread { result.success(x) }
            } catch (e: Exception) {
                runOnUiThread { result.error("failed", e.message, null) }
            }
        }.start()
    }

    /** Opening files in other apps, and sharing them: the "fluidtransfer/shell" channel. */
    private fun onShell(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "defaultApp" -> {
                    val r = packageManager.resolveActivity(viewIntent(call.argument<String>("path")!!), 0)
                    // "android" is the system's own chooser: there is no default.
                    val a = r?.activityInfo?.takeIf { it.packageName != "android" }
                    result.success(if (a == null) emptyList<Any>() else listOf(entry(a.packageName, a.name, r.loadLabel(packageManager).toString())))
                }
                "apps" -> result.success(
                    packageManager.queryIntentActivities(viewIntent(call.argument<String>("path")!!), 0)
                        .filter { it.activityInfo.exported && it.activityInfo.packageName != packageName }
                        .map { entry(it.activityInfo.packageName, it.activityInfo.name, it.loadLabel(packageManager).toString()) }
                )
                "open" -> {
                    startActivity(viewIntent(call.argument<String>("path")!!))
                    result.success(true)
                }
                "openWith" -> {
                    val parts = call.argument<String>("app")!!.split("/")
                    startActivity(viewIntent(call.argument<String>("path")!!).setComponent(ComponentName(parts[0], parts[1])))
                    result.success(true)
                }
                "chooser" -> {
                    startActivity(Intent.createChooser(viewIntent(call.argument<String>("path")!!), null))
                    result.success(true)
                }
                "share" -> {
                    val uris = ArrayList(call.argument<List<String>>("paths")!!.map { uriOf(it) })
                    val i = if (uris.size == 1) Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
                    else Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                    i.type = if (uris.size == 1) mimeOf(call.argument<List<String>>("paths")!![0]) else "*/*"
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    startActivity(Intent.createChooser(i, null))
                    result.success(true)
                }
                "pdfPages" -> inBackground(result) { pdf(call) { it.pageCount } }
                "pdfPage" -> inBackground(result) {
                    pdf(call) { r ->
                        r.openPage(call.argument<Int>("page")!!).use { page ->
                            val w = call.argument<Int>("width")!!
                            val b = Bitmap.createBitmap(w, maxOf(1, w * page.height / page.width), Bitmap.Config.ARGB_8888)
                            b.eraseColor(Color.WHITE)
                            page.render(b, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            val out = ByteArrayOutputStream()
                            b.compress(Bitmap.CompressFormat.PNG, 100, out)
                            b.recycle()
                            out.toByteArray()
                        }
                    }
                }
                "mayInstall" -> result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())
                "installApk" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                        result.success("permission")
                    } else {
                        startActivity(
                            Intent(Intent.ACTION_VIEW)
                                .setDataAndType(uriOf(call.argument<String>("path")!!), "application/vnd.android.package-archive")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        )
                        result.success("ok")
                    }
                }
                "volumes" -> result.success(volumes())
                "onBattery" -> {
                    val b = applicationContext.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                    result.success((b?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) == 0)
                }
                "metered" -> result.success((getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager).isActiveNetworkMetered)
                "keySave" -> {
                    val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, secretKey()) }
                    val sealed = c.iv + c.doFinal(call.argument<String>("password")!!.toByteArray())
                    val kept = getSharedPreferences("secrets", MODE_PRIVATE).edit()
                        .putString(call.argument<String>("url"), Base64.encodeToString(sealed, Base64.NO_WRAP)).commit()
                    result.success(kept)
                }
                "keyFind" -> {
                    val sealed = getSharedPreferences("secrets", MODE_PRIVATE).getString(call.argument<String>("url"), null)
                    if (sealed == null) result.success(null)
                    else {
                        val b = Base64.decode(sealed, Base64.NO_WRAP)
                        val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, secretKey(), GCMParameterSpec(128, b, 0, 12)) }
                        result.success(String(c.doFinal(b, 12, b.size - 12)))
                    }
                }
                else -> result.notImplemented()
            }
        } catch (e: ActivityNotFoundException) {
            result.success(false)
        } catch (e: Exception) {
            result.error("failed", e.message, null)
        }
    }

    /** Passwords are encrypted with a key that never leaves the phone's key store. */
    private fun secretKey(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey("fluidfiles", null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(
                KeyGenParameterSpec.Builder("fluidfiles", KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build()
            )
        }.generateKey()
    }

    /** The phone's storage, SD cards and USB sticks. */
    private fun volumes(): List<Map<String, Any?>> {
        val storage = getSystemService(Context.STORAGE_SERVICE) as StorageManager
        return storage.storageVolumes.mapNotNull { v ->
            val dir = when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R -> v.directory
                v.isPrimary -> Environment.getExternalStorageDirectory()
                v.uuid != null -> File("/storage/${v.uuid}")
                else -> null
            }
            if (dir == null || (v.state != Environment.MEDIA_MOUNTED && v.state != Environment.MEDIA_MOUNTED_READ_ONLY)) null
            else {
                val total = try { StatFs(dir.path).totalBytes } catch (e: Exception) { -1L }
                mapOf("path" to dir.path, "name" to v.getDescription(this), "removable" to v.isRemovable, "total" to total)
            }
        }
    }

    /** The browser comes back here at the end of a sign-in. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.data?.takeIf { it.scheme == packageName }?.let { shell?.invokeMethod("link", it.toString()) }
    }

    private fun entry(pkg: String, cls: String, name: String) = mapOf("id" to "$pkg/$cls", "name" to name)

    private fun uriOf(path: String): Uri = FileProvider.getUriForFile(this, "$packageName.files", File(path))

    private fun mimeOf(path: String): String =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(path.substringAfterLast('.', "").lowercase()) ?: "application/octet-stream"

    private fun viewIntent(path: String): Intent = Intent(Intent.ACTION_VIEW)
        .setDataAndType(uriOf(path), mimeOf(path))
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            (getSystemService(Context.STORAGE_SERVICE) as StorageManager).unregisterStorageVolumeCallback(volumeWatch as StorageManager.StorageVolumeCallback)
        }
        try { unregisterReceiver(media) } catch (e: IllegalArgumentException) { }
        hidden?.close()
        hidden = null
        shell = null
        multicast?.release()
        multicast = null
        super.onDestroy()
    }
}
