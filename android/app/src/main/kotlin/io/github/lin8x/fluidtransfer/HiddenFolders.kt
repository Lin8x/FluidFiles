package io.github.lin8x.fluidtransfer

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Process
import android.os.RemoteException
import android.system.OsConstants
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import rikka.shizuku.Shizuku

/**
 * The "fluidtransfer/hidden" channel: Android/data and Android/obb. Since Android 11 no app may look
 * in there, whatever it's allowed to do, so the work goes to [FileHelper] through Shizuku.
 */
class HiddenFolders(private val activity: Activity, messenger: BinaryMessenger) {
    private class Call(val result: MethodChannel.Result, val rows: ArrayList<String> = ArrayList())

    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "fluidtransfer/hidden").apply { setMethodCallHandler(::on) }
    private var helper: IFileHelper? = null
    private var binding = false
    private val waiting = ArrayList<() -> Unit>()
    private val calls = HashMap<Int, Call>()

    private val args = Shizuku.UserServiceArgs(ComponentName(activity.packageName, FileHelper::class.java.name))
        .daemon(false).processNameSuffix("files").tag("files").version(version())

    private val conn = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, binder: IBinder?) {
            main.post {
                binding = false
                helper = if (binder != null && binder.pingBinder()) IFileHelper.Stub.asInterface(binder) else null
                val w = ArrayList(waiting)
                waiting.clear()
                w.forEach { it() }
            }
        }

        override fun onServiceDisconnected(name: ComponentName) { main.post { lost() } }
    }

    private val received = Shizuku.OnBinderReceivedListener { changed() }
    private val dead = Shizuku.OnBinderDeadListener { main.post { lost(); changed() } }
    private val answered = Shizuku.OnRequestPermissionResultListener { _, _ -> changed() }

    init {
        Shizuku.addBinderReceivedListenerSticky(received)
        Shizuku.addBinderDeadListener(dead)
        Shizuku.addRequestPermissionResultListener(answered)
    }

    fun close() {
        Shizuku.removeBinderReceivedListener(received)
        Shizuku.removeBinderDeadListener(dead)
        Shizuku.removeRequestPermissionResultListener(answered)
        channel.setMethodCallHandler(null)
        try { if (helper != null || binding) Shizuku.unbindUserService(args, conn, true) } catch (_: Exception) { }
        lost()
    }

    private fun changed() { main.post { channel.invokeMethod("changed", null) } }

    /** The helper stopped: nothing it was asked will be answered any more. */
    private fun lost() {
        helper = null
        binding = false
        val w = ArrayList(waiting)
        waiting.clear()
        w.forEach { it() }
        val open = ArrayList(calls.values)
        calls.clear()
        open.forEach { gone(it.result) }
    }

    /** Not an errno: the helper never started or went away, which isn't the folder's fault. */
    private fun gone(r: MethodChannel.Result) = r.error("$HELPER_GONE", "Shizuku's helper stopped", null)

    @Suppress("DEPRECATION")
    private fun version(): Int = activity.packageManager.getPackageInfo(activity.packageName, 0).versionCode

    private fun manager(): Intent? = activity.packageManager.getLaunchIntentForPackage(MANAGER)

    /** What's missing before the helper can work. "open" means Android doesn't hide the folders. */
    private fun state(): String = when {
        Build.VERSION.SDK_INT < Build.VERSION_CODES.R -> "open"
        // Shizuku works with the rights of adb, which can only see the main user's storage.
        Process.myUid() / 100000 != 0 -> "otherUser"
        !Shizuku.pingBinder() -> if (manager() == null) "missing" else "stopped"
        Shizuku.isPreV11() || Shizuku.getVersion() < 10 -> "old"
        Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED -> "ready"
        Shizuku.shouldShowRequestPermissionRationale() -> "denied"
        else -> "ask"
    }

    private fun on(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "state" -> result.success(state())
                "ask" -> { Shizuku.requestPermission(1); result.success(null) }
                "manager" -> {
                    activity.startActivity(manager() ?: Intent(Intent.ACTION_VIEW, Uri.parse("https://shizuku.rikka.app/")))
                    result.success(null)
                }
                "control" -> { helper?.control(call.argument<Int>("id")!!, call.argument<String>("what")!!); result.success(null) }
                "run" -> withHelper(result) { h -> run(h, call, result) }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("${OsConstants.EIO}", e.message, null)
        }
    }

    private fun withHelper(result: MethodChannel.Result, then: (IFileHelper) -> Unit) {
        val go = { helper?.let(then) ?: gone(result) }
        if (helper != null) { go(); return }
        if (state() != "ready") { gone(result); return }
        waiting.add(go)
        if (!binding) {
            binding = true
            Shizuku.bindUserService(args, conn)
            // Shizuku says nothing when the helper can't start.
            main.postDelayed({ if (binding) lost() }, 15000)
        }
    }

    private fun run(h: IFileHelper, call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Int>("id")!!
        calls[id] = Call(result)
        val reply = object : IFileReply.Stub() {
            override fun rows(json: String) { main.post { calls[id]?.rows?.add(json) } }
            override fun progress(bytes: Long, name: String) {
                main.post { if (calls.containsKey(id)) channel.invokeMethod("progress", mapOf("id" to id, "bytes" to bytes, "name" to name)) }
            }

            override fun end(errno: Int, message: String, text: String) {
                main.post {
                    val c = calls.remove(id) ?: return@post
                    if (errno == 0) c.result.success(mapOf("rows" to c.rows, "text" to text))
                    else c.result.error("$errno", message, null)
                }
            }
        }
        try {
            h.run(id, call.argument<String>("op")!!, call.argument<List<String>>("args")!!.toTypedArray(), reply)
        } catch (e: RemoteException) {
            calls.remove(id)
            gone(result)
        }
    }

    private companion object {
        const val HELPER_GONE = -1
        const val MANAGER = "moe.shizuku.privileged.api"
    }
}
