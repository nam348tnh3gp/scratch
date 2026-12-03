package com.tgfn.scratch

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.net.LocalServerSocket
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.os.Process
import android.system.Os
import android.provider.Settings
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Bản `am` chạy TRONG tiến trình app, theo kiến trúc termux-am-socket: `/system/bin/am` gọi `cmd activity`
 * và bị Android từ chối khi chạy từ shell của app ("Failed transaction"), nên client `scratch-am` gửi lệnh
 * qua socket UNIX (files/apps/scratch-am/am.sock), app gọi thẳng startActivity/startService/sendBroadcast.
 *
 * Giao thức giống Termux: client gửi MỘT chuỗi lệnh kiểu shell (tách bằng [tokenize]), rồi đóng chiều ghi;
 * server trả "mã_thoát\0stdout\0stderr". Chỉ uid của app (và root) được kết nối.
 */
class AmServer(
    private val activity: Activity,
    private val socketPath: String,
    private val isForeground: () -> Boolean = { true }
) {
    private val ui = Handler(Looper.getMainLooper())
    private var localSocket: LocalSocket? = null
    private var server: LocalServerSocket? = null
    @Volatile private var running = false

    fun start() {
        if (running) return
        try {
            val f = File(socketPath)
            f.parentFile?.mkdirs()
            f.delete()
            val ls = LocalSocket()
            ls.bind(LocalSocketAddress(socketPath, LocalSocketAddress.Namespace.FILESYSTEM))
            try { Os.chmod(socketPath, 384 /* 0600 */) } catch (_: Exception) {}
            val srv = LocalServerSocket(ls.fileDescriptor)
            localSocket = ls
            server = srv
            running = true
            Thread({
                while (running) {
                    val c = try { srv.accept() } catch (e: Exception) { break }
                    Thread({ serve(c) }, "scratch-am-client").start()
                }
            }, "scratch-am-server").start()
        } catch (e: Exception) {
            Log.e("scratch-am", "không mở được socket $socketPath", e)
        }
    }

    fun stop() {
        running = false
        try { server?.close() } catch (_: Exception) {}
        try { localSocket?.close() } catch (_: Exception) {}
        server = null; localSocket = null
        try { File(socketPath).delete() } catch (_: Exception) {}
    }

    private fun serve(c: LocalSocket) {
        val out = StringBuilder()
        val err = StringBuilder()
        var rc = 1
        try {
            val uid = c.peerCredentials.uid
            if (uid != Process.myUid() && uid != 0) {
                err.append("Error: uid $uid không được phép kết nối\n")
            } else {
                val text = String(c.inputStream.readBytes(), Charsets.UTF_8)
                val args = tokenize(text)
                rc = try { run(args, out, err) } catch (e: Exception) { err.append("Exception: $e\n"); 1 }
            }
        } catch (e: Exception) {
            err.append("Error: $e\n")
        }
        try {
            c.outputStream.write("${if (rc in 0..255) rc else 1}\u0000$out\u0000$err".toByteArray(Charsets.UTF_8))
            c.outputStream.flush()
            c.shutdownOutput()
        } catch (_: Exception) {
        } finally {
            try { c.close() } catch (_: Exception) {}
        }
    }

    /** Tách chuỗi lệnh như shell: khoảng trắng, '...', "...", \x và $'...' (đầu ra của bash `printf %q`). */
    private fun tokenize(s: String): List<String> {
        val res = ArrayList<String>()
        val cur = StringBuilder()
        var has = false
        var i = 0
        while (i < s.length) {
            val ch = s[i]
            when {
                ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' -> { if (has) { res += cur.toString(); cur.setLength(0); has = false }; i++ }
                ch == '\'' -> { has = true; i++; while (i < s.length && s[i] != '\'') cur.append(s[i++]); i++ }
                ch == '"' -> {
                    has = true; i++
                    while (i < s.length && s[i] != '"') {
                        if (s[i] == '\\' && i + 1 < s.length && s[i + 1] in "\"\\$`") i++
                        cur.append(s[i++])
                    }
                    i++
                }
                ch == '$' && i + 1 < s.length && s[i + 1] == '\'' -> {
                    has = true; i += 2
                    while (i < s.length && s[i] != '\'') {
                        if (s[i] == '\\' && i + 1 < s.length) {
                            i++
                            when (val e = s[i]) {
                                'n' -> cur.append('\n'); 't' -> cur.append('\t'); 'r' -> cur.append('\r')
                                'e', 'E' -> cur.append('\u001b'); 'a' -> cur.append('\u0007'); 'b' -> cur.append('\b')
                                'x' -> { var j = i + 1; var v = 0; while (j < s.length && j < i + 3 && s[j].digitToIntOrNull(16) != null) { v = v * 16 + s[j].digitToInt(16); j++ }; cur.append(v.toChar()); i = j - 1 }
                                in '0'..'7' -> { var j = i; var v = 0; while (j < s.length && j < i + 3 && s[j] in '0'..'7') { v = v * 8 + (s[j] - '0'); j++ }; cur.append(v.toChar()); i = j - 1 }
                                else -> cur.append(e)
                            }
                            i++
                        } else cur.append(s[i++])
                    }
                    i++
                }
                ch == '\\' -> { has = true; i++; if (i < s.length) cur.append(s[i++]) }
                else -> { has = true; cur.append(ch); i++ }
            }
        }
        if (has) res += cur.toString()
        return res
    }

    private val usage = """usage: scratch-am start|startservice|broadcast [options] [<URI> | <PACKAGE> | <COMPONENT>]
  -a <ACTION> -d <DATA_URI> -t <MIME> -c <CATEGORY> -n <COMPONENT> -p <PACKAGE> -f <FLAGS>
  -e|--es <K> <V>  --esn <K>  --ez <K> <true|false>  --ei <K> <int>  --el <K> <long>  --ef <K> <float>  --eu <K> <uri>
  --activity-new-task --activity-clear-top --activity-single-top --activity-clear-task --activity-no-history
  --user <N>, -W, -S, -D, -R: nhận nhưng bỏ qua
"""

    private fun run(a: List<String>, out: StringBuilder, err: StringBuilder): Int {
        if (a.isEmpty() || a[0] == "help" || a[0] == "-h" || a[0] == "--help") { out.append(usage); return if (a.isEmpty()) 1 else 0 }
        val kind = when (a[0]) {
            "start", "start-activity" -> 0
            "startservice", "start-service", "startfgservice", "start-foreground-service" -> 1
            "broadcast" -> 2
            else -> { err.append("Error: lệnh con không hỗ trợ: ${a[0]} (có: start, startservice, broadcast)\n"); return 1 }
        }
        val acts = ArrayList<(Intent) -> Unit>()
        var data: Uri? = null
        var type: String? = null
        var positional: String? = null
        var i = 1
        fun need(n: Int, opt: String): Boolean {
            if (i + n > a.size - 1) { err.append("Error: thiếu tham số cho $opt\n"); return false }
            return true
        }
        while (i < a.size) {
            val o = a[i]
            when {
                o == "-a" -> { if (!need(1, o)) return 1; val v = a[i + 1]; acts += { it.action = v }; i += 2 }
                o == "-d" -> { if (!need(1, o)) return 1; data = Uri.parse(a[i + 1]); i += 2 }
                o == "-t" -> { if (!need(1, o)) return 1; type = a[i + 1]; i += 2 }
                o == "-c" -> { if (!need(1, o)) return 1; val v = a[i + 1]; acts += { it.addCategory(v) }; i += 2 }
                o == "-p" -> { if (!need(1, o)) return 1; val v = a[i + 1]; acts += { it.`package` = v }; i += 2 }
                o == "-n" -> {
                    if (!need(1, o)) return 1
                    val c = ComponentName.unflattenFromString(a[i + 1])
                    if (c == null) { err.append("Error: component sai: ${a[i + 1]}\n"); return 1 }
                    acts += { it.component = c }; i += 2
                }
                o == "-f" -> {
                    if (!need(1, o)) return 1
                    val v = a[i + 1].let { if (it.startsWith("0x")) it.substring(2).toLong(16).toInt() else it.toInt() }
                    acts += { it.addFlags(v) }; i += 2
                }
                o == "-e" || o == "--es" -> { if (!need(2, o)) return 1; val k = a[i + 1]; val v = a[i + 2]; acts += { it.putExtra(k, v) }; i += 3 }
                o == "--esn" -> { if (!need(1, o)) return 1; val k = a[i + 1]; acts += { it.putExtra(k, null as String?) }; i += 2 }
                o == "--ez" -> {
                    if (!need(2, o)) return 1; val k = a[i + 1]
                    val v = when (a[i + 2].lowercase()) { "true", "t", "1" -> true; "false", "f", "0" -> false
                        else -> { err.append("Error: --ez cần true/false\n"); return 1 } }
                    acts += { it.putExtra(k, v) }; i += 3
                }
                o == "--ei" -> { if (!need(2, o)) return 1; val k = a[i + 1]; val v = a[i + 2].toInt(); acts += { it.putExtra(k, v) }; i += 3 }
                o == "--el" -> { if (!need(2, o)) return 1; val k = a[i + 1]; val v = a[i + 2].toLong(); acts += { it.putExtra(k, v) }; i += 3 }
                o == "--ef" -> { if (!need(2, o)) return 1; val k = a[i + 1]; val v = a[i + 2].toFloat(); acts += { it.putExtra(k, v) }; i += 3 }
                o == "--eu" -> { if (!need(2, o)) return 1; val k = a[i + 1]; val v = Uri.parse(a[i + 2]); acts += { it.putExtra(k, v) }; i += 3 }
                o == "--user" -> { i += 2 }
                o == "-W" || o == "-S" || o == "-D" || o == "-R" || o == "--wait" -> i += 1
                o == "--activity-new-task" -> { acts += { it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }; i++ }
                o == "--activity-clear-top" -> { acts += { it.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP) }; i++ }
                o == "--activity-single-top" -> { acts += { it.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP) }; i++ }
                o == "--activity-clear-task" -> { acts += { it.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TASK) }; i++ }
                o == "--activity-no-history" -> { acts += { it.addFlags(Intent.FLAG_ACTIVITY_NO_HISTORY) }; i++ }
                o.startsWith("-") && o.length > 1 -> { err.append("Error: tuỳ chọn không hỗ trợ: $o\n"); return 1 }
                else -> { positional = o; i++ }
            }
        }
        val pos = positional
        val intent = when {
            pos == null -> Intent()
            pos.contains(':') -> Intent.parseUri(pos, Intent.URI_INTENT_SCHEME)
            pos.contains('/') -> Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                .setComponent(ComponentName.unflattenFromString(pos))
            else -> Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setPackage(pos)
        }
        acts.forEach { it(intent) }
        when {
            data != null && type != null -> intent.setDataAndType(data, type)
            data != null -> intent.data = data
            type != null -> intent.type = type
        }
        if (kind == 0) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (intent.action == null && intent.component == null && intent.`package` == null && intent.data == null) {
            err.append("Error: thiếu intent (cần -a, -n, -d hoặc <URI>/<PACKAGE>)\n"); return 1
        }

        // Android 10+: app ở nền chỉ mở được Activity/Service khi có quyền "Hiển thị trên ứng dụng khác" (như Termux)
        if (kind != 2 && Build.VERSION.SDK_INT >= 29 && !isForeground() && !Settings.canDrawOverlays(activity)) {
            err.append("Error: cần quyền \"Hiển thị trên ứng dụng khác\" cho ${activity.packageName} (app đang ở nền).\n" +
                "Mở app lên rồi chạy: scratch-am start -a android.settings.action.MANAGE_OVERLAY_PERMISSION -d package:${activity.packageName}\n")
            return 1
        }

        val latch = CountDownLatch(1)
        val msg = StringBuilder()
        val emsg = StringBuilder()
        var rc = 0
        ui.post {
            try {
                when (kind) {
                    0 -> { msg.append("Starting: $intent\n"); activity.startActivity(intent) }
                    1 -> {
                        msg.append("Starting service: $intent\n")
                        if (activity.startService(intent) == null) { emsg.append("Error: không tìm thấy service\n"); rc = 1 }
                    }
                    else -> { msg.append("Broadcasting: $intent\n"); activity.sendBroadcast(intent); msg.append("Broadcast completed\n") }
                }
            } catch (e: android.content.ActivityNotFoundException) {
                emsg.append("Error: Activity not started, unable to resolve $intent\n"); rc = 1
            } catch (e: Exception) {
                emsg.append("Error: $e\n"); rc = 1
            }
            latch.countDown()
        }
        if (!latch.await(10, TimeUnit.SECONDS)) { err.append("Error: app không phản hồi (đang ở nền?)\n"); return 1 }
        out.append(msg); err.append(emsg)
        return rc
    }
}
