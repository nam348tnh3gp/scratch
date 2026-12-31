package com.tgfn.scratch

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.system.Os
import android.util.Log
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ViewGroup
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import com.tgfn.scratch.terminal.KeyHandler
import com.tgfn.scratch.terminal.TerminalSession
import com.tgfn.scratch.terminal.TerminalSessionClient
import com.tgfn.scratch.view.TerminalView
import com.tgfn.scratch.view.TerminalViewClient
import java.io.File

/**
 * Terminal đầy đủ dựa trên terminal-emulator + terminal-view của Termux (Apache 2.0):
 * shell tương tác chạy trên PTY thật, giao diện vẽ bằng TerminalView (ANSI, vi/top, chuột,
 * cuộn lịch sử, chọn/copy/dán, phím cứng...). Xem NOTICE.md.
 */
class MainActivity : AppCompatActivity() {

    /** Một tab = một TerminalSession + nút tab. */
    private class Tab(val id: Int, val label: String, val session: TerminalSession, val button: Button)

    private val tabs = mutableListOf<Tab>()
    private var current: Tab? = null
    private var abi = "arm64-v8a"

    private lateinit var terminalView: TerminalView
    private lateinit var contentHolder: FrameLayout
    private lateinit var tabStrip: LinearLayout
    private lateinit var tabScroll: HorizontalScrollView
    private lateinit var ctrlBtn: Button
    private lateinit var altBtn: Button

    // Màn hình cài đặt lần đầu (thanh tiến trình); null khi không hiển thị.
    private var setupBar: ProgressBar? = null
    private var setupStatus: TextView? = null
    private var setupPercent: TextView? = null

    // CTRL/ALT giống Termux: chạm = dùng cho một phím kế tiếp; nhấn giữ = khoá.
    private var ctrlActive = false
    private var ctrlLocked = false
    private var altActive = false
    private var altLocked = false

    private var textSizeDp = 12

    /** Cỡ chữ terminal (chụm để phóng/thu) được nhớ qua lần mở lại app, kể cả khi xoá task. */
    private fun loadTextSize() {
        try {
            textSizeDp = getSharedPreferences("terminal", Context.MODE_PRIVATE)
                .getInt("text_size_dp", textSizeDp).coerceIn(6, 32)
        } catch (_: Exception) { }
    }

    private fun saveTextSize() {
        try {
            getSharedPreferences("terminal", Context.MODE_PRIVATE).edit().putInt("text_size_dp", textSizeDp).apply()
        } catch (_: Exception) { }
    }

    private val appPkg = "com.tgfn.scratch"
    private val hardPrefix = "/data/data/$appPkg/files/usr"
    private val hardRootfs = "/data/data/$appPkg/files/rootfs"
    private val hardHome = "/data/data/$appPkg/files/home"

    private val nativeLibDir: String
        get() = applicationInfo.nativeLibraryDir

    private val nativeBusyboxPath: String
        get() = "$nativeLibDir/libbusybox.so"

    /**
     * BusyBox chọn applet theo tên được gọi (argv[0]); "libbusybox.so" không phải applet nên báo
     * "applet not found". Symlink "busybox-native" (bắt đầu bằng "busybox") trỏ tới file native
     * giúp `bb --list`, `bb ls`... chạy đúng.
     */
    private val busyboxLinkPath: String
        get() = "$hardPrefix/bin/busybox-native"

    private val amSocketPath: String
        get() = "/data/data/$appPkg/files/apps/scratch-am/am.sock"

    /** Client socket của scratch-am (native, đóng gói trong APK như libbusybox.so) -> $PREFIX/bin/scratch-am-socket */
    private fun ensureAmSocketLink() {
        try {
            val target = File("$nativeLibDir/libscratch-am-socket.so")
            val linkPath = "$hardPrefix/bin/scratch-am-socket"
            val link = File(linkPath)
            link.parentFile?.mkdirs()
            if (!target.exists()) return
            if (link.exists() && link.canonicalPath == target.canonicalPath) return
            link.delete()
            Os.symlink(target.path, linkPath)
        } catch (_: Exception) {
        }
    }

    private fun ensureBusyboxLink() {
        try {
            val link = File(busyboxLinkPath)
            link.parentFile?.mkdirs()
            val target = File(nativeBusyboxPath)
            if (!target.exists()) return
            if (link.exists() && link.canonicalPath == target.canonicalPath) return
            link.delete()
            Os.symlink(nativeBusyboxPath, busyboxLinkPath)
        } catch (_: Exception) {
        }
    }

    /** Shell mặc định: bash của prefix nếu đã cài (kèm APK hoặc cài bằng spm), nếu không thì mksh của Android. */
    private fun loginShell(): String {
        val bash = File("$hardPrefix/bin/bash")
        return if (bash.isFile && bash.canExecute()) bash.path else "/system/bin/sh"
    }

    /** Danh sách .deb kèm APK cho [abi], đã sắp xếp (rỗng nếu APK không kèm gói nào). */
    private fun bundledDebs(abi: String): List<String> =
        try {
            (assets.list("$abi/boot") ?: emptyArray()).filter { it.endsWith(".deb") }.sorted()
        } catch (_: Exception) {
            emptyList()
        }

    /** Có gói kèm APK cần cài (lần chạy đầu hoặc APK mới hơn)? Dùng để quyết định có hiện thanh tiến trình không. */
    private fun needsBundledInstall(abi: String): Boolean {
        val debs = bundledDebs(abi)
        if (debs.isEmpty()) return false
        val marker = File("$hardPrefix/var/lib/spm/.bundled")
        return !(marker.exists() && marker.readText() == debs.joinToString("\n") && File("$hardPrefix/bin/bash").exists())
    }

    /**
     * Cài các gói .deb kèm trong APK (thư mục assets/<abi>/boot, file .deb: bash, readline, ncurses) vào prefix ở lần chạy đầu
     * hoặc khi APK mang bản mới hơn. Ghi vào cơ sở dữ liệu spm nên `spm list/upgrade/remove` thấy các gói này.
     * [report] nhận (phần trăm tổng 0..100, dòng trạng thái) để cập nhật thanh tiến trình; gọi từ luồng đang chạy hàm này.
     * Lỗi ở bước này không làm app dừng: shell tự quay về mksh.
     */
    private fun installBundledPackages(abi: String, report: ((Int, String) -> Unit)? = null) {
        try {
            val debs = bundledDebs(abi)
            if (debs.isEmpty()) return
            if (!needsBundledInstall(abi)) return
            val dbDir = File("$hardPrefix/var/lib/spm")
            val marker = File(dbDir, ".bundled")
            val signature = debs.joinToString("\n")
            File(dbDir, "installed").mkdirs()

            val installer = DebInstaller(File(hardPrefix), "data/data/$appPkg/files/usr")
            val total = debs.size
            for ((index, deb) in debs.withIndex()) {
                // tên file: <gói>_<phiên bản>_<arch>.deb
                val parts = deb.removeSuffix(".deb").split('_')
                if (parts.size < 3) continue
                val name = parts[0]
                val version = parts[1]
                val label = "Đang cài $name $version (${index + 1}/$total)"
                report?.invoke(index * 100 / total, label)
                val files = assets.open("$abi/boot/$deb").use { input ->
                    installer.install(input) { pct ->
                        report?.invoke((index * 100 + pct) / total, label)
                    }
                }
                File(dbDir, "installed/$name").writeText(version + "\n" + files.joinToString("\n") + "\n")
            }
            marker.writeText(signature)
            report?.invoke(100, "Hoàn tất")
        } catch (e: Exception) {
            android.util.Log.e("scratch", "cài gói kèm APK thất bại", e)
        }
    }

    /** Màn hình chờ có thanh tiến trình, hiện trong lúc cài gói kèm APK ở luồng nền. */
    private fun showSetupScreen() {
        val title = TextView(this).apply {
            text = "tgfn scratch"
            textSize = 22f
            setTextColor(0xFFE6EDF3.toInt())
            gravity = Gravity.CENTER
        }
        val status = TextView(this).apply {
            text = "Đang chuẩn bị môi trường…"
            textSize = 14f
            setTextColor(0xFF8B949E.toInt())
            gravity = Gravity.CENTER
            setPadding(0, dpToPx(20), 0, dpToPx(10))
        }
        val bar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            isIndeterminate = false
            max = 100
            progress = 0
            progressTintList = ColorStateList.valueOf(0xFF3FB950.toInt())
            progressBackgroundTintList = ColorStateList.valueOf(0xFF21262D.toInt())
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dpToPx(8))
        }
        val percent = TextView(this).apply {
            text = "0%"
            textSize = 12f
            setTextColor(0xFF8B949E.toInt())
            gravity = Gravity.CENTER
            setPadding(0, dpToPx(8), 0, 0)
        }
        setupStatus = status
        setupBar = bar
        setupPercent = percent
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(0xFF000000.toInt())
            setPadding(dpToPx(32), dpToPx(32), dpToPx(32), dpToPx(32))
            addView(title)
            addView(status)
            addView(bar)
            addView(percent)
        }
        setContentView(box)
    }

    /** Gọi trên luồng UI. */
    private fun updateSetupScreen(percent: Int, message: String) {
        val p = percent.coerceIn(0, 100)
        setupBar?.progress = p
        setupPercent?.text = "$p%"
        setupStatus?.text = message
    }

    /** Dựng thư mục/spm, cài gói kèm APK, tạo công cụ shell. Chạy được ở luồng nền (không đụng tới UI). */
    private fun prepareEnvironment(abi: String, report: ((Int, String) -> Unit)? = null) {
        report?.invoke(0, "Chuẩn bị thư mục và spm…")
        bootstrapRootfsAndSpm(abi)
        installBundledPackages(abi, report)
        ensureBusyboxLink()
        ensureShellRc()
    }

    /** File khởi tạo cho mksh tương tác (qua biến ENV): prompt, hàm bb/spm, màu cho ls. */
    private fun ensureShellRc() {
        // '§' là ký tự '$' dành cho shell (tránh Kotlin nội suy).
        val rc = """
            # tạo tự động bởi tgfn scratch - sẽ bị ghi đè mỗi lần mở app
            export PS1='§ '
            export HISTFILE="$hardHome/.sh_history"
            export HISTSIZE=2000
            bb() {
              if [ -x "$busyboxLinkPath" ]; then
                "$busyboxLinkPath" "§@"
              else
                sh "$hardPrefix/bin/busybox" "§@"
              fi
            }
            spm() { sh "$hardPrefix/bin/spm" "§@"; }
            if bb ls --color=auto / >/dev/null 2>&1; then
              alias ls='bb ls --color=auto'
            fi
            alias ll='ls -la'
        """.trimIndent().replace('§', '$') + "\n"
        try {
            File(hardHome).mkdirs()
            File("$hardHome/.mkshrc").writeText(rc)
        } catch (_: Exception) {
        }
        ensureShellTools()
    }

    /**
     * Hàm shell trong ~/.mkshrc chỉ có ở mksh; bash (và mọi shell/chương trình khác) cần file thật trong PATH.
     * Tạo `bb` (chạy busybox) và ~/.bashrc mặc định (alias ls/ll) nếu chưa có.
     */
    private fun ensureShellTools() {
        try {
            val bbScript = File("$hardPrefix/bin/bb")
            bbScript.parentFile?.mkdirs()
            bbScript.writeText("#!/system/bin/sh\nexec \"$busyboxLinkPath\" \"§@\"\n".replace('§', '$'))
            bbScript.setReadable(true, false)
            bbScript.setExecutable(true, false)

            // scratch-am: gom đối số thành MỘT chuỗi shell-quote rồi đưa cho scratch-am-socket (client native, port từ termux-am-socket)
            ensureAmSocketLink()
            val am = File("$hardPrefix/bin/scratch-am")
            am.writeText(
                ("#!/system/bin/sh\n" +
                 "# am chạy trong ứng dụng: scratch-am start|startservice|broadcast [tuỳ chọn] (xem: scratch-am help)\n" +
                 "unset LD_LIBRARY_PATH LD_PRELOAD\n" +
                 "cmd=''\n" +
                 "for a in \"§@\"; do\n" +
                 "  q=§(printf '%s' \"§a\" | sed \"s/'/'\\\\\\\\''/g\")\n" +
                 "  cmd=\"§cmd '§q'\"\n" +
                 "done\n" +
                 "exec \"$hardPrefix/bin/scratch-am-socket\" \"§cmd\"\n").replace('§', '$')
            )
            am.setReadable(true, false)
            am.setExecutable(true, false)

            // scratch-setup-storage: nhờ scratch-am mở StorageSetupActivity (xin quyền + tạo ~/storage) rồi chờ ~/storage/.ok
            val setup = File("$hardPrefix/bin/scratch-setup-storage")
            setup.writeText(
                ("#!/system/bin/sh\n" +
                 "# Cấp quyền bộ nhớ và tạo ~/storage (shared, downloads, dcim, pictures, music, movies, external-N)\n" +
                 "unset LD_LIBRARY_PATH LD_PRELOAD\n" +
                 "rm -f \"§HOME/storage/.ok\"\n" +
                 "§PREFIX/bin/scratch-am start -n com.tgfn.scratch/.StorageSetupActivity >/dev/null || { echo 'Không mở được hộp thoại cấp quyền (hãy để app ở màn hình chính). Có thể cấp thủ công: Cài đặt > Ứng dụng > tgfn scratch > Quyền > Bộ nhớ.' >&2; exit 1; }\n" +
                 "echo 'Hãy cấp quyền Bộ nhớ trong hộp thoại hiện ra.'\n" +
                 "i=0\n" +
                 "while [ §i -lt 60 ]; do\n" +
                 "  if [ -e \"§HOME/storage/.ok\" ]; then echo 'Xong: ~/storage/shared, downloads, dcim, pictures, music, movies'; exit 0; fi\n" +
                 "  i=§((i+1)); sleep 1\n" +
                 "done\n" +
                 "echo 'Chưa thấy ~/storage: quyền bị từ chối hoặc hộp thoại chưa được trả lời.' >&2\n" +
                 "exit 1\n").replace('§', '$')
            )
            setup.setReadable(true, false)
            setup.setExecutable(true, false)

            val bashrc = File("$hardHome/.bashrc")
            if (!bashrc.exists()) {
                bashrc.writeText(
                    "# tạo tự động lần đầu bởi tgfn scratch - sửa thoải mái\n" +
                    "alias ls='bb ls --color=auto'\n" +
                    "alias ll='ls -la'\n"
                )
            }
        } catch (_: Exception) {
        }
    }

    private fun buildEnv(): Array<String> {
        // JNI gọi clearenv() nên phải truyền lại các biến của Android (ANDROID_ROOT, ANDROID_DATA...).
        val env = LinkedHashMap<String, String>(System.getenv())
        env["PREFIX"] = hardPrefix
        env["ROOTFS"] = hardRootfs
        env["HOME"] = hardHome
        env["TMPDIR"] = "$hardPrefix/tmp"
        env["NATIVE_LIB"] = nativeLibDir
        env["BUSYBOX_BIN"] = busyboxLinkPath
        env["PATH"] = "$hardPrefix/bin:$hardPrefix/sbin:/system/bin:/system/xbin"
        // Android 7+ package binaries use DT_RUNPATH; a global library path can shadow system libraries.
        env.remove("LD_LIBRARY_PATH")
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["LANG"] = "en_US.UTF-8"
        env["SHELL"] = loginShell()
        // Giống prompt mặc định của Termux (packages/bash/etc-bash.bashrc): \w hiện thư mục hiện tại, $HOME rút thành ~
        // (vd ~/y2mate). mksh không hiểu \w nên ~/.mkshrc vẫn đặt lại PS1 riêng.
        env["PS1"] = "\\[\\e[0;32m\\]\\w\\[\\e[0m\\] \\[\\e[0;97m\\]\\$\\[\\e[0m\\] "
        env["ENV"] = "$hardHome/.mkshrc"
        env.remove("LD_PRELOAD")
        return env.map { "${it.key}=${it.value}" }.toTypedArray()
    }

    private fun Button.compact() {
        minWidth = 0
        minimumWidth = 0
        minHeight = 0
        minimumHeight = 0
    }

    private fun dpToPx(dp: Int): Int = (dp * resources.displayMetrics.density).toInt()

    // ------------------------------------------------------------------
    // Callback từ TerminalSession (luôn chạy trên luồng UI)
    // ------------------------------------------------------------------

    private val sessionClient = object : TerminalSessionClient {
        override fun onTextChanged(changedSession: TerminalSession) {
            if (current?.session === changedSession) terminalView.onScreenUpdated()
        }

        override fun onTitleChanged(changedSession: TerminalSession) {}

        override fun onSessionFinished(finishedSession: TerminalSession) {
            // Giống Termux: shell đã in "[Process completed (code N) - press Enter]"; Enter sẽ đóng tab
            // (nếu là tab cuối cùng thì đóng cả app, xem getSessionFinishedHint).
            tabs.firstOrNull { it.session === finishedSession }?.let {
                it.button.text = "${it.label} ✓"
            }
        }

        override fun getSessionFinishedHint(finishedSession: TerminalSession): String =
            SessionStore.finishHint(finishedSession)

        override fun onCopyTextToClipboard(session: TerminalSession, text: String?) {
            if (text.isNullOrEmpty()) return
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("", text))
        }

        override fun onPasteTextFromClipboard(session: TerminalSession?) {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val clip = cm.primaryClip ?: return
            if (clip.itemCount == 0) return
            val text = clip.getItemAt(0).coerceToText(this@MainActivity).toString()
            if (text.isNotEmpty()) session?.emulator?.paste(text)
        }

        override fun onBell(session: TerminalSession) {}

        override fun onColorsChanged(session: TerminalSession) {
            if (current?.session === session) terminalView.onScreenUpdated()
        }

        override fun onTerminalCursorStateChange(state: Boolean) {}

        override fun setTerminalShellPid(session: TerminalSession, pid: Int) {}

        override fun getTerminalCursorStyle(): Int? = null

        override fun logError(tag: String?, message: String?) { Log.e(tag, message ?: "") }
        override fun logWarn(tag: String?, message: String?) { Log.w(tag, message ?: "") }
        override fun logInfo(tag: String?, message: String?) { Log.i(tag, message ?: "") }
        override fun logDebug(tag: String?, message: String?) { Log.d(tag, message ?: "") }
        override fun logVerbose(tag: String?, message: String?) { Log.v(tag, message ?: "") }
        override fun logStackTraceWithMessage(tag: String?, message: String?, e: Exception?) {
            Log.e(tag, message ?: "", e)
        }
        override fun logStackTrace(tag: String?, e: Exception?) { Log.e(tag, "", e) }
    }

    // ------------------------------------------------------------------
    // Callback từ TerminalView (phím, cử chỉ)
    // ------------------------------------------------------------------

    private val viewClient = object : TerminalViewClient {
        override fun onScale(scale: Float): Float {
            if (scale < 0.9f || scale > 1.1f) {
                textSizeDp = (textSizeDp + if (scale > 1f) 1 else -1).coerceIn(6, 32)
                terminalView.setTextSize(dpToPx(textSizeDp))
                saveTextSize()
                return 1.0f
            }
            return scale
        }

        override fun onSingleTapUp(e: MotionEvent) {
            showKeyboard()
        }

        override fun shouldBackButtonBeMappedToEscape(): Boolean = false
        override fun shouldEnforceCharBasedInput(): Boolean = true
        override fun shouldUseCtrlSpaceWorkaround(): Boolean = false
        override fun isTerminalViewSelected(): Boolean = true
        override fun copyModeChanged(copyMode: Boolean) {}

        override fun onKeyDown(keyCode: Int, e: KeyEvent, session: TerminalSession): Boolean {
            // Shell đã thoát: Enter đóng tab (giống Termux); đóng tab cuối cùng thì thoát luôn app.
            if (keyCode == KeyEvent.KEYCODE_ENTER && !session.isRunning) {
                tabs.firstOrNull { it.session === session }?.let { closeTab(it, exitIfLast = true) }
                return true
            }
            return false
        }

        override fun onKeyUp(keyCode: Int, e: KeyEvent): Boolean = false
        override fun onLongPress(event: MotionEvent): Boolean = false

        override fun readControlKey(): Boolean = consumeCtrl()
        override fun readAltKey(): Boolean = consumeAlt()
        override fun readShiftKey(): Boolean = false
        override fun readFnKey(): Boolean = false

        override fun onCodePoint(codePoint: Int, ctrlDown: Boolean, session: TerminalSession): Boolean = false
        override fun onEmulatorSet() {}

        override fun logError(tag: String?, message: String?) { Log.e(tag, message ?: "") }
        override fun logWarn(tag: String?, message: String?) { Log.w(tag, message ?: "") }
        override fun logInfo(tag: String?, message: String?) { Log.i(tag, message ?: "") }
        override fun logDebug(tag: String?, message: String?) { Log.d(tag, message ?: "") }
        override fun logVerbose(tag: String?, message: String?) { Log.v(tag, message ?: "") }
        override fun logStackTraceWithMessage(tag: String?, message: String?, e: Exception?) {
            Log.e(tag, message ?: "", e)
        }
        override fun logStackTrace(tag: String?, e: Exception?) { Log.e(tag, "", e) }
    }

    private fun showKeyboard() {
        terminalView.requestFocus()
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
        imm.showSoftInput(terminalView, InputMethodManager.SHOW_IMPLICIT)
    }

    // ------------------------------------------------------------------
    // CTRL / ALT
    // ------------------------------------------------------------------

    private fun consumeCtrl(): Boolean {
        if (!ctrlActive) return false
        if (!ctrlLocked) {
            ctrlActive = false
            ctrlBtn.post { updateToggle(ctrlBtn, "CTRL", false, false) }
        }
        return true
    }

    private fun consumeAlt(): Boolean {
        if (!altActive) return false
        if (!altLocked) {
            altActive = false
            altBtn.post { updateToggle(altBtn, "ALT", false, false) }
        }
        return true
    }

    private fun updateToggle(btn: Button, label: String, active: Boolean, locked: Boolean) {
        when {
            locked -> {
                btn.setBackgroundColor(0xFFF85149.toInt())
                btn.setTextColor(0xFFFFFFFF.toInt())
            }
            active -> {
                btn.setBackgroundColor(0xFFD29922.toInt())
                btn.setTextColor(0xFF000000.toInt())
            }
            else -> {
                btn.setBackgroundColor(0xFF21262D.toInt())
                btn.setTextColor(0xFFE6EDF3.toInt())
            }
        }
        btn.text = if (locked) "$label*" else label
    }

    private fun toggleButton(label: String, isCtrl: Boolean): Button = Button(this).apply {
        text = label
        textSize = 11f
        isAllCaps = false
        isFocusable = false
        typeface = Typeface.MONOSPACE
        layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { rightMargin = 8 }
        setOnClickListener {
            if (isCtrl) {
                ctrlActive = !ctrlActive
                if (!ctrlActive) ctrlLocked = false
                updateToggle(this, label, ctrlActive, ctrlLocked)
            } else {
                altActive = !altActive
                if (!altActive) altLocked = false
                updateToggle(this, label, altActive, altLocked)
            }
        }
        setOnLongClickListener {
            if (isCtrl) {
                ctrlLocked = !ctrlActive
                ctrlActive = !ctrlActive
                updateToggle(this, label, ctrlActive, ctrlLocked)
            } else {
                altLocked = !altActive
                altActive = !altActive
                updateToggle(this, label, altActive, altLocked)
            }
            true
        }
        updateToggle(this, label, false, false)
    }

    /** Gửi một phím đặc biệt (mũi tên, Home, Esc...) kèm CTRL/ALT đang bật. */
    private fun sendKey(keyCode: Int) {
        if (current == null) return
        var mod = 0
        if (consumeCtrl()) mod = mod or KeyHandler.KEYMOD_CTRL
        if (consumeAlt()) mod = mod or KeyHandler.KEYMOD_ALT
        terminalView.handleKeyCode(keyCode, mod)
    }

    /** Gửi một ký tự như bàn phím ảo (CTRL/ALT đang bật được áp dụng qua viewClient). */
    private fun sendChar(c: Char) {
        if (current == null) return
        terminalView.inputCodePoint(TerminalView.KEY_EVENT_SOURCE_VIRTUAL_KEYBOARD, c.code, false, false)
    }

    private fun sendText(text: String) {
        current?.session?.write(text)
    }

    private fun smallButton(label: String, bg: Int = 0xFF21262D.toInt(), fg: Int = 0xFFE6EDF3.toInt(), onClick: () -> Unit): Button =
        Button(this).apply {
            text = label
            textSize = 11f
            isAllCaps = false
            // Nút không được giành focus của TerminalView (nếu không bàn phím sẽ mất kết nối).
            isFocusable = false
            typeface = Typeface.MONOSPACE
            setTextColor(fg)
            setBackgroundColor(bg)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { rightMargin = 8 }
            setOnClickListener { onClick() }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        abi = resolveSupportedAbi()
        if (needsBundledInstall(abi)) {
            // Lần chạy đầu / APK mới: cài gói kèm APK ở luồng nền và hiện thanh tiến trình
            // (trước đây việc này chạy ngay trên luồng UI nên màn hình đứng im).
            showSetupScreen()
            Thread({
                try {
                    prepareEnvironment(abi) { pct, msg -> runOnUiThread { updateSetupScreen(pct, msg) } }
                } catch (e: Exception) {
                    Log.e("scratch", "chuẩn bị môi trường thất bại", e)
                }
                runOnUiThread {
                    if (!isFinishing && !isDestroyed) {
                        setupBar = null; setupStatus = null; setupPercent = null
                        buildMainUi()
                    }
                }
            }, "scratch-setup").start()
        } else {
            prepareEnvironment(abi)
            buildMainUi()
        }
    }

    /** Dựng giao diện terminal chính và mở phiên đầu tiên (chạy trên luồng UI, sau khi môi trường sẵn sàng). */
    private fun buildMainUi() {
        loadTextSize()
        startRequestWatcher()
        // Nút "Exit" trên thông báo: đóng app (onDestroy sẽ kết thúc các shell và tắt dịch vụ nền).
        ScratchService.exitHandler = { runOnUiThread { finishAndRemoveTask() } }
        // ---- Vùng terminal ----
        terminalView = TerminalView(this, null).apply {
            setTerminalViewClient(viewClient)
            setTextSize(dpToPx(textSizeDp))
            isFocusable = true
            isFocusableInTouchMode = true
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        }

        contentHolder = FrameLayout(this).apply {
            setBackgroundColor(0xFF000000.toInt())
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
            addView(terminalView)
        }

        // ---- Thanh tab phiên: [sh 1][sh 2]...  [+] ----
        tabStrip = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }

        tabScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            addView(tabStrip)
        }

        val addBtn = Button(this).apply {
            text = "+"
            textSize = 16f
            isAllCaps = false
            isFocusable = false
            typeface = Typeface.MONOSPACE
            setTextColor(0xFFFFFFFF.toInt())
            setBackgroundColor(0xFF238636.toInt())
            compact()
            minWidth = 72
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { leftMargin = 8 }
            setOnClickListener { addSession() }
        }

        val tabBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(0xFF0D1117.toInt())
            setPadding(10, 6, 10, 6)
            addView(tabScroll)
            addView(addBtn)
        }

        // ---- Hàng phím phụ (như Termux): ESC TAB CTRL ALT, mũi tên, Home/End/PgUp/PgDn, ký tự hay dùng ----
        ctrlBtn = toggleButton("CTRL", true)
        altBtn = toggleButton("ALT", false)

        val keysRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(smallButton("ESC") { sendKey(KeyEvent.KEYCODE_ESCAPE) })
            addView(smallButton("TAB") { sendKey(KeyEvent.KEYCODE_TAB) })
            addView(ctrlBtn)
            addView(altBtn)
            addView(smallButton("←") { sendKey(KeyEvent.KEYCODE_DPAD_LEFT) })
            addView(smallButton("↓") { sendKey(KeyEvent.KEYCODE_DPAD_DOWN) })
            addView(smallButton("↑") { sendKey(KeyEvent.KEYCODE_DPAD_UP) })
            addView(smallButton("→") { sendKey(KeyEvent.KEYCODE_DPAD_RIGHT) })
            addView(smallButton("HOME") { sendKey(KeyEvent.KEYCODE_MOVE_HOME) })
            addView(smallButton("END") { sendKey(KeyEvent.KEYCODE_MOVE_END) })
            addView(smallButton("PGUP") { sendKey(KeyEvent.KEYCODE_PAGE_UP) })
            addView(smallButton("PGDN") { sendKey(KeyEvent.KEYCODE_PAGE_DOWN) })
            for (c in listOf('-', '/', '|', '~', '\\', '_', '$', '&', '*', '"', '\'', '`', ':', ';')) {
                addView(smallButton(c.toString()) { sendChar(c) })
            }
        }
        val keysBar = HorizontalScrollView(this).apply {
            setBackgroundColor(0xFF121212.toInt())
            isHorizontalScrollBarEnabled = false
            setPadding(10, 6, 10, 2)
            addView(keysRow)
        }

        // ---- Thanh lệnh nhanh: gõ sẵn lệnh vào shell ----
        val colorDemo = "printf '\\033[1mbold\\033[0m \\033[4munderline\\033[0m \\033[7minverse\\033[0m\\n'; " +
            "for i in 0 1 2 3 4 5 6 7; do printf \"\\033[3\${i}m%s \\033[9\${i}m%s \\033[4\${i}m  \\033[0m \" \$i \$i; done; echo"

        val quickCmds = listOf(
            "bb list" to "bb --list | tr '\\n' ' '; echo\r",
            "spm update" to "spm update\r",
            "spm upgrade" to "spm upgrade\r",
            "spm list" to "spm list\r",
            "ls usr" to "ls -la \$PREFIX/bin \$PREFIX/var/lib/spm \$PREFIX/var/cache/spm\r",
            "colors" to "$colorDemo\r",
            "clear" to "\u000c",
            "^C" to "\u0003",
            "^D" to "\u0004"
        )

        val quickRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            quickCmds.forEach { (label, cmd) ->
                addView(smallButton(label) { sendText(cmd) })
            }
        }
        val quickBar = HorizontalScrollView(this).apply {
            setBackgroundColor(0xFF121212.toInt())
            isHorizontalScrollBarEnabled = false
            setPadding(10, 2, 10, 8)
            addView(quickRow)
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xFF000000.toInt())
            setPadding(0, 48, 0, 0)
            addView(tabBar)
            addView(contentHolder)
            addView(keysBar)
            addView(quickBar)
        }

        setContentView(root)

        restoreOrCreateSessions()
        terminalView.post { showKeyboard() }
    }

    private fun resolveSupportedAbi(): String {
        val supported = listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86")
        for (abi in Build.SUPPORTED_ABIS) {
            if (abi in supported) return abi
        }
        return "arm64-v8a"
    }

    private fun assetExists(path: String): Boolean {
        return try {
            assets.open(path).close()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun extractAssetPath(assetPath: String, destFile: File, executable: Boolean): Boolean {
        if (!assetExists(assetPath)) return false
        destFile.parentFile?.mkdirs()
        assets.open(assetPath).use { input ->
            destFile.outputStream().use { output ->
                input.copyTo(output)
            }
        }
        destFile.setReadable(true, false)
        if (executable) {
            destFile.setExecutable(true, false)
        }
        return true
    }

    /** URL repo spm theo ABI: arm64-v8a -> aarch64, armeabi-v7a -> arm, x86_64 -> x86_64, x86 -> i686. */
    private fun spmRepoUrlForAbi(abi: String): String {
        val arch = when (abi) {
            "arm64-v8a" -> "aarch64"
            "armeabi-v7a" -> "arm"
            "x86_64" -> "x86_64"
            "x86" -> "i686"
            else -> "aarch64"
        }
        return "https://nam348tnh3gp.github.io/scratch/$arch"
    }

    private fun bootstrapRootfsAndSpm(abi: String) {
        listOf(
            "$hardRootfs/bin",
            "$hardRootfs/sbin",
            "$hardRootfs/etc/spm",
            "$hardRootfs/proc",
            "$hardRootfs/sys",
            "$hardRootfs/dev",
            "$hardRootfs/tmp",
            "$hardRootfs/var",
            "$hardRootfs/run",
            "$hardRootfs/mnt",
            "$hardRootfs/home",
            "$hardRootfs/root",
            "$hardRootfs/usr/bin",
            "$hardRootfs/usr/sbin",
            "$hardRootfs/usr/lib",
            "$hardPrefix/bin",
            "$hardPrefix/sbin",
            "$hardPrefix/lib",
            "$hardPrefix/etc/spm",
            "$hardPrefix/var/lib/spm/installed",
            "$hardPrefix/var/cache/spm",
            "$hardPrefix/var/repo",
            "$hardPrefix/tmp",
            hardHome
        ).forEach { path ->
            File(path).mkdirs()
        }

        val repoFile = File("$hardPrefix/etc/spm/repo")
        val currentRepo = if (repoFile.exists()) repoFile.readText().trim() else ""
        // Mới cài, hoặc còn giá trị mặc định cũ (thư mục cục bộ) -> trỏ đến repo trên GitHub Pages theo ABI.
        // Repo do người dùng tự đặt thì giữ nguyên.
        if (currentRepo.isEmpty() || currentRepo == "$hardPrefix/var/repo") {
            repoFile.writeText(spmRepoUrlForAbi(abi) + "\n")
        }

        val rootfsRepoFile = File("$hardRootfs/etc/spm/repo")
        if (!rootfsRepoFile.exists()) {
            rootfsRepoFile.writeText("/repo\n")
        }

        // Bản spm thật nằm ở assets/<abi>/spm (nguồn: scripts/spm); stub này chỉ dùng nếu asset bị thiếu.
        val fallbackSpm = """#!/bin/sh
echo "spm: APK thiếu asset spm, hãy build lại APK" >&2
exit 1
""".trimIndent()

        val prefixSpm = File("$hardPrefix/bin/spm")
        prefixSpm.writeText(fallbackSpm)
        prefixSpm.setReadable(true, false)
        prefixSpm.setExecutable(true, false)
        extractAssetPath("$abi/spm", prefixSpm, executable = true)

        // Index ban đầu (offline) lấy từ APK; chỉ ghi khi chưa có để không đè index tải bằng `spm update` từ GitHub Pages.
        val indexFile = File("$hardPrefix/var/lib/spm/index")
        if (!indexFile.exists() || indexFile.length() == 0L) {
            extractAssetPath("$abi/spm-index", indexFile, executable = false)
        }
        val localIndex = File("$hardPrefix/var/repo/index")
        File("$hardPrefix/var/repo").mkdirs()
        // Gói busybox kèm APK làm repo cục bộ dự phòng (tên file lấy từ cột 3 của index trong APK).
        val seedIndex = File("$hardPrefix/var/repo/index.seed")
        extractAssetPath("$abi/spm-index", seedIndex, executable = false)
        val busyboxPkgName = if (seedIndex.exists()) {
            seedIndex.readLines().map { it.split('|') }
                .firstOrNull { it.size >= 3 && it[0] == "busybox" }?.get(2)
        } else null
        if (busyboxPkgName != null && !busyboxPkgName.startsWith("http")) {
            val ext = if (busyboxPkgName.endsWith(".deb")) "deb" else "tar.gz"
            extractAssetPath("$abi/busybox-pkg.$ext", File("$hardPrefix/var/repo/$busyboxPkgName"), executable = false)
            seedIndex.copyTo(localIndex, overwrite = true)
        }
        seedIndex.delete()

        val rootfsSpm = File("$hardRootfs/usr/bin/spm")
        rootfsSpm.writeText(prefixSpm.readText())
        rootfsSpm.setReadable(true, false)
        rootfsSpm.setExecutable(true, false)
    }

    // ------------------------------------------------------------------
    // Quản lý phiên
    // ------------------------------------------------------------------

    private fun addSession() {
        if (tabs.size >= MAX_SESSIONS) {
            Toast.makeText(this, "Tối đa $MAX_SESSIONS phiên", Toast.LENGTH_SHORT).show()
            return
        }
        val id = SessionStore.allocateId()

        // Shell tương tác (mksh của Android) chạy trên PTY thật; ENV trỏ tới ~/.mkshrc.
        val shellPath = loginShell()
        val session = TerminalSession(
            shellPath,
            hardHome,
            arrayOf(File(shellPath).name),
            buildEnv(),
            5000,
            sessionClient
        )

        val label = "${File(shellPath).name} $id"
        SessionStore.entries.add(SessionStore.Entry(id, label, session))
        val tab = attachTab(id, label, session)
        selectTab(tab)
        notifySessions()
    }

    /** Tạo nút tab cho một phiên (mới tạo hoặc khôi phục từ [SessionStore]) và thêm vào thanh tab. */
    private fun attachTab(id: Int, label: String, session: TerminalSession): Tab {
        val button = Button(this).apply {
            text = label
            textSize = 12f
            isAllCaps = false
            isFocusable = false
            typeface = Typeface.MONOSPACE
            compact()
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { rightMargin = 6 }
        }
        val tab = Tab(id, label, session, button)
        button.setOnClickListener { selectTab(tab) }
        button.setOnLongClickListener {
            confirmClose(tab)
            true
        }
        tabs.add(tab)
        tabStrip.addView(button)
        return tab
    }

    /**
     * Mở lại app khi các phiên vẫn đang chạy (dịch vụ nền giữ tiến trình sau khi app bị vuốt khỏi gần đây): gắn lại
     * từng phiên vào giao diện mới, giống Termux. Chưa có phiên nào thì tạo phiên đầu tiên.
     */
    private fun restoreOrCreateSessions() {
        val saved = SessionStore.entries.toList()
        if (saved.isEmpty()) {
            addSession()
            return
        }
        for (entry in saved) {
            entry.session.updateTerminalSessionClient(sessionClient)
            val tab = attachTab(entry.id, entry.label, entry.session)
            if (!entry.session.isRunning) tab.button.text = "${entry.label} ✓"
        }
        selectTab(tabs.firstOrNull { it.id == SessionStore.currentId } ?: tabs.last())
        notifySessions()
    }

    private fun selectTab(tab: Tab) {
        current = tab
        SessionStore.currentId = tab.id
        // Tiến trình của phiên bắt đầu khi view biết kích thước (attachSession -> updateSize).
        terminalView.attachSession(tab.session)
        terminalView.onScreenUpdated()
        tabs.forEach { styleTab(it, it === tab) }
        tabScroll.post { tabScroll.smoothScrollTo(tab.button.left, 0) }
        terminalView.requestFocus()
    }

    private fun styleTab(tab: Tab, selected: Boolean) {
        tab.button.setBackgroundColor(if (selected) 0xFF1F6FEB.toInt() else 0xFF21262D.toInt())
        tab.button.setTextColor(if (selected) 0xFFFFFFFF.toInt() else 0xFF8B949E.toInt())
    }

    private fun confirmClose(tab: Tab) {
        AlertDialog.Builder(this)
            .setTitle("Đóng ${tab.label}?")
            .setMessage("Tiến trình shell của phiên này sẽ bị dừng.")
            .setPositiveButton("Đóng") { _, _ -> closeTab(tab) }
            .setNegativeButton("Hủy", null)
            .show()
    }

    /**
     * Đóng một tab. Tab cuối cùng: nếu [exitIfLast] (bấm Enter sau khi shell đã thoát, giống Termux) thì đóng cả app,
     * ngược lại (giữ tab bấm nút đóng) thì mở sẵn một phiên mới để luôn có ít nhất một tab.
     */
    private fun closeTab(tab: Tab, exitIfLast: Boolean = false) {
        val idx = tabs.indexOf(tab)
        if (idx < 0) return
        tab.session.finishIfRunning()
        tabs.removeAt(idx)
        SessionStore.entries.removeAll { it.session === tab.session }
        tabStrip.removeView(tab.button)
        if (tabs.isEmpty() && exitIfLast) {
            current = null
            exitApp()
            return
        }
        notifySessions()
        if (tabs.isEmpty()) {
            // Luôn giữ ít nhất một phiên.
            current = null
            addSession()
        } else if (current === tab) {
            selectTab(tabs[minOf(idx, tabs.size - 1)])
        }
    }

    /** Như nút Exit trên thông báo: dừng dịch vụ nền (xoá thông báo, nhả wake lock) rồi đóng app. */
    private fun exitApp() {
        SessionStore.killAll()
        ScratchService.stop(this)
        finishAndRemoveTask()
    }

    /** Cập nhật thông báo "Scratch - N sessions" (và bật dịch vụ nền ở lần gọi đầu). */
    private fun notifySessions() {
        ScratchService.update(this, tabs.size)
    }

    @Volatile private var fg = false
    override fun onResume() { super.onResume(); fg = true }
    override fun onPause() { fg = false; super.onPause() }

    private var amServer: AmServer? = null

    private fun startRequestWatcher() {
        if (amServer == null) amServer = AmServer(this, amSocketPath) { fg }.also { it.start() }
    }

    override fun onDestroy() {
        super.onDestroy()
        ScratchService.exitHandler = null
        amServer?.stop(); amServer = null
        if (ScratchService.isRunning) {
            // Như Termux: vuốt app khỏi danh sách gần đây hay bấm Back chỉ đóng giao diện. Các shell và wake lock vẫn chạy
            // (dịch vụ nền giữ tiến trình); mở lại app là thấy đủ các tab. Muốn dừng hẳn thì dùng nút Exit trên thông báo.
            SessionStore.currentId = current?.id ?: SessionStore.currentId
            SessionStore.entries.forEach { it.session.updateTerminalSessionClient(SessionStore.headlessClient) }
        } else {
            // Không có dịch vụ nền giữ tiến trình: như trước đây, đóng hết shell.
            SessionStore.killAll()
        }
        tabs.clear()
    }

    companion object {
        private const val MAX_SESSIONS = 8
    }
}
