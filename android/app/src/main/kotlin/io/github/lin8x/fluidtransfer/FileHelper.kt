package io.github.lin8x.fluidtransfer

import android.os.RemoteException
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import org.json.JSONArray
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import kotlin.system.exitProcess

/**
 * Runs in its own process with the rights of `adb shell` (or root), started by Shizuku when the
 * person allows it. That is the way Android has left open to Android/data and Android/obb.
 * It only does what [IFileHelper] asks, and only this app gets its binder.
 */
class FileHelper : IFileHelper.Stub() {
    private class Job {
        @Volatile var paused = false
        @Volatile var canceled = false
    }

    private class Canceled : Exception()

    private val pool = Executors.newCachedThreadPool()
    private val jobs = ConcurrentHashMap<Int, Job>()

    override fun destroy() = exitProcess(0)

    override fun control(id: Int, what: String) {
        val j = jobs[id] ?: return
        when (what) {
            "pause" -> j.paused = true
            "resume" -> j.paused = false
            "cancel" -> j.canceled = true
        }
    }

    override fun run(id: Int, op: String, args: Array<String>, reply: IFileReply) {
        val job = Job()
        jobs[id] = job
        pool.execute {
            try {
                val r = work(op, args, reply, job)
                reply.end(0, "", r)
            } catch (e: RemoteException) {
                // The app is gone.
            } catch (e: Throwable) {
                val errno = when {
                    e is Canceled -> OsConstants.ECANCELED
                    e is ErrnoException -> e.errno
                    e.cause is ErrnoException -> (e.cause as ErrnoException).errno
                    else -> OsConstants.EIO
                }
                try { reply.end(errno, Os.strerror(errno), "") } catch (_: RemoteException) { }
            } finally {
                jobs.remove(id)
            }
        }
    }

    private fun work(op: String, a: Array<String>, reply: IFileReply, job: Job): String {
        when (op) {
            "stat" -> return statOf(File(a[0]))?.let { row(File(a[0]), it).toString() } ?: ""
            "list" -> {
                val rows = Rows(reply)
                for (n in names(File(a[0]))) {
                    val f = File(a[0], n)
                    statOf(f)?.let { rows.add(row(f, it)) }
                }
                rows.flush()
            }
            "count" -> return names(File(a[0])).count { !it.startsWith(".") }.toString()
            "mkdir" -> mkdirs(File(a[0]))
            // O_EXCL: never empties a file that's there.
            "create" -> Os.close(Os.open(a[0], OsConstants.O_CREAT or OsConstants.O_EXCL or OsConstants.O_WRONLY, 0x1B0))
            "rename" -> Os.rename(a[0], a[1])
            "move" -> try {
                Os.rename(a[0], a[1])
            } catch (e: ErrnoException) {
                if (e.errno != OsConstants.EXDEV) throw e
                copyAll(File(a[0]), File(a[1]), job) { _, _ -> }
                delete(File(a[0]))
            }
            "delete" -> delete(File(a[0]))
            "size" -> {
                var bytes = 0L
                var files = 0
                for (x in a) walk(File(x), job) { _, st -> if (!isDir(st)) { bytes += st.st_size; files++ } }
                return "$bytes $files"
            }
            "find" -> {
                val q = a[1].lowercase()
                val hidden = a[2] == "true"
                val rows = Rows(reply)
                var n = 0
                fun look(d: File) {
                    val kids = try { names(d) } catch (e: ErrnoException) { return }
                    for (name in kids) {
                        if (n >= 2000) return
                        if (job.canceled) throw Canceled()
                        if (!hidden && name.startsWith(".")) continue
                        val f = File(d, name)
                        val st = statOf(f) ?: continue
                        if (name.lowercase().contains(q)) { rows.add(row(f, st).put(f.path)); n++ }
                        if (isDir(st)) look(f)
                    }
                }
                look(File(a[0]))
                rows.flush()
            }
            "copy" -> {
                var last = 0L
                copyAll(File(a[0]), File(a[1]), job) { bytes, name ->
                    val now = System.currentTimeMillis()
                    if (now - last > 80) { last = now; reply.progress(bytes, name) }
                }
            }
            else -> throw ErrnoException(op, OsConstants.ENOSYS)
        }
        return ""
    }

    /** Sends rows in parts, as one call can only carry so much. */
    private class Rows(val reply: IFileReply) {
        private var part = JSONArray()
        fun add(r: JSONArray) {
            part.put(r)
            if (part.length() >= 200) flush()
        }

        fun flush() {
            if (part.length() > 0) reply.rows(part.toString())
            part = JSONArray()
        }
    }

    private fun row(f: File, st: StructStat): JSONArray =
        JSONArray().put(f.name).put(isDir(st)).put(st.st_size).put(st.st_mtime * 1000)

    private fun isDir(st: StructStat) = OsConstants.S_ISDIR(st.st_mode)

    /** Null when it isn't there. Links aren't followed, so nothing outside is ever touched. */
    private fun statOf(f: File): StructStat? = try {
        Os.lstat(f.path)
    } catch (e: ErrnoException) {
        if (e.errno == OsConstants.ENOENT || e.errno == OsConstants.ENOTDIR) null else throw e
    }

    /** What's in [d]. File.list() only says null for every problem, so the reason is looked up. */
    private fun names(d: File): Array<String> {
        d.list()?.let { return it }
        if (!isDir(Os.stat(d.path))) throw ErrnoException("list", OsConstants.ENOTDIR)
        Os.close(Os.open(d.path, OsConstants.O_RDONLY, 0))
        throw ErrnoException("list", OsConstants.EACCES)
    }

    private fun mkdirs(d: File) {
        if (statOf(d) != null) return
        d.parentFile?.let { mkdirs(it) }
        Os.mkdir(d.path, 0x1F8)
    }

    private fun delete(f: File) {
        val st = Os.lstat(f.path)
        if (isDir(st)) for (n in names(f)) delete(File(f, n))
        Os.remove(f.path)
    }

    private fun walk(f: File, job: Job, each: (File, StructStat) -> Unit) {
        if (job.canceled) throw Canceled()
        val st = statOf(f) ?: return
        each(f, st)
        if (isDir(st)) for (n in names(f)) walk(File(f, n), job, each)
    }

    private fun copyAll(from: File, to: File, job: Job, progress: (Long, String) -> Unit) {
        var done = 0L
        val buf = ByteArray(256 * 1024)
        walk(from, job) { f, st ->
            val dst = if (f == from) to else File(to, f.path.substring(from.path.length + 1))
            if (isDir(st)) mkdirs(dst)
            else if (!OsConstants.S_ISLNK(st.st_mode)) {
                dst.parentFile?.let { mkdirs(it) }
                // Written under another name first, so a half copied file never looks finished.
                val part = File("${dst.path}.ftpart")
                try {
                    FileInputStream(f).use { i ->
                        FileOutputStream(part).use { o ->
                            while (true) {
                                while (job.paused && !job.canceled) Thread.sleep(50)
                                if (job.canceled) throw Canceled()
                                val n = i.read(buf)
                                if (n < 0) break
                                o.write(buf, 0, n)
                                done += n
                                progress(done, f.name)
                            }
                        }
                    }
                    Os.rename(part.path, dst.path)
                } catch (e: Throwable) {
                    part.delete()
                    throw e
                }
                dst.setLastModified(st.st_mtime * 1000)
            }
        }
    }
}
