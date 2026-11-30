package com.tgfn.scratch

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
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
    private class Tab(val id: Int, val session: TerminalSession, val button: Button)

    private val tabs = mutableListOf<Tab>()
    private var current: Tab? = null
    private var nextId = 1
    private var abi = "arm64-v8a"

    private lateinit var terminalView: TerminalView
    private lateinit var contentHolder: FrameLayout
    private lateinit var tabStrip: LinearLayout
    private lateinit var tabScroll: HorizontalScrollView
    private lateinit var ctrlBtn: Button
    private lateinit var altBtn: Button

    // CTRL/ALT giống Termux: chạm = dùng cho một phím kế tiếp; nhấn giữ = khoá.
    private var ctrlActive = false
    private var ctrlLocked = false
    private var altActive = false
    private var altLocked = false

    private var textSizeDp = 12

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

    /** File khởi tạo cho mksh tương tác (qua biến ENV): prompt, hàm bb/spm, màu cho ls. */
    private fun ensureShellRc() {
        // '§' là ký tự '$' dành cho shell (tránh Kotlin nội suy).
        val rc = """
            # tạo tự động bởi tgfn scratch - sẽ bị ghi đè mỗi lần mở app
            export PS1='§{PWD} § '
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
        env["LD_LIBRARY_PATH"] = "$nativeLibDir:$hardPrefix/lib"
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["LANG"] = "en_US.UTF-8"
        env["SHELL"] = "/system/bin/sh"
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
            // Giống Termux: shell đã in "[Process completed ... - press Enter]"; Enter sẽ đóng tab.
            tabs.firstOrNull { it.session === finishedSession }?.let {
                it.button.text = "sh ${it.id} ✓"
            }
        }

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
            // Shell đã thoát: Enter đóng tab (giống Termux).
            if (keyCode == KeyEvent.KEYCODE_ENTER && !session.isRunning) {
                tabs.firstOrNull { it.session === session }?.let { closeTab(it) }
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
        bootstrapRootfsAndSpm(abi)
        ensureBusyboxLink()
        ensureShellRc()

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

        addSession()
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
        if (!repoFile.exists()) {
            repoFile.writeText("$hardPrefix/var/repo\n")
        }

        val rootfsRepoFile = File("$hardRootfs/etc/spm/repo")
        if (!rootfsRepoFile.exists()) {
            rootfsRepoFile.writeText("/repo\n")
        }

        val fallbackSpm = """#!/bin/sh
set -eu

APP_PREFIX="$hardPrefix"
CONF="${'$'}APP_PREFIX/etc/spm/repo"
DB="${'$'}APP_PREFIX/var/lib/spm"
CACHE="${'$'}APP_PREFIX/var/cache/spm"
INDEX="${'$'}DB/index"
mkdir -p "${'$'}DB/installed" "${'$'}CACHE"

die() { echo "spm: ${'$'}*" >&2; exit 1; }

fetch() {
  [ -s "${'$'}CONF" ] || die "chưa đặt repo: ${'$'}CONF"
  r=${'$'}(cat "${'$'}CONF")
  case "${'$'}r" in
    http://*|https://*) wget -q -O "${'$'}2" "${'$'}r/${'$'}1" || { rm -f "${'$'}2"; return 1; } ;;
    *) cp "${'$'}r/${'$'}1" "${'$'}2" ;;
  esac
}

need_index() { [ -s "${'$'}INDEX" ] || die "chưa có index, chạy: spm update"; }
entry() { grep "^${'$'}1|" "${'$'}INDEX" | head -n 1 || true; }
field() { echo "${'$'}1" | cut -d'|' -f"${'$'}2"; }
inst_ver() { if [ -f "${'$'}DB/installed/${'$'}1" ]; then head -n 1 "${'$'}DB/installed/${'$'}1"; fi; }

install_one() {
  name="${'$'}1"
  e=${'$'}(entry "${'$'}name")
  [ -n "${'$'}e" ] || die "không tìm thấy gói: ${'$'}name"
  ver=${'$'}(field "${'$'}e" 2); file=${'$'}(field "${'$'}e" 3); sum=${'$'}(field "${'$'}e" 4); deps=${'$'}(field "${'$'}e" 5)
  cur=${'$'}(inst_ver "${'$'}name")
  if [ "${'$'}cur" = "${'$'}ver" ]; then echo "${'$'}name ${'$'}ver đã cài."; return 0; fi

  for d in ${'$'}(echo "${'$'}deps" | tr ',' ' '); do
    [ -n "${'$'}d" ] && install_one "${'$'}d"
  done

  echo "Tải ${'$'}name ${'$'}ver ..."
  fetch "${'$'}file" "${'$'}CACHE/${'$'}file" || die "tải thất bại: ${'$'}file"
  echo "${'$'}sum  ${'$'}CACHE/${'$'}file" | sha256sum -c - >/dev/null 2>&1     || { rm -f "${'$'}CACHE/${'$'}file"; die "sai checksum: ${'$'}file"; }

  tmp="${'$'}DB/new.list"
  tar -tzf "${'$'}CACHE/${'$'}file" | sed 's|^\./||' | grep -v '/$' | grep -v '^$' | sort > "${'$'}tmp" || true

  st="${'$'}CACHE/stage.${'$'}$$"
  rm -rf "${'$'}st"; mkdir -p "${'$'}st"
  tar -xzf "${'$'}CACHE/${'$'}file" -C "${'$'}st"
  while read -r f; do
    [ -n "${'$'}f" ] || continue
    mkdir -p "${'$'}APP_PREFIX/${'$'}(dirname "${'$'}f")"
    mv -f "${'$'}st/${'$'}f" "${'$'}APP_PREFIX/${'$'}f"
  done < "${'$'}tmp"
  rm -rf "${'$'}st"

  { echo "${'$'}ver"; cat "${'$'}tmp"; } > "${'$'}DB/installed/${'$'}name.new"
  if [ -f "${'$'}DB/installed/${'$'}name" ]; then
    tail -n +2 "${'$'}DB/installed/${'$'}name" | while read -r f; do
      grep -qxF "${'$'}f" "${'$'}tmp" || rm -f "${'$'}APP_PREFIX/${'$'}f"
    done
  fi
  mv "${'$'}DB/installed/${'$'}name.new" "${'$'}DB/installed/${'$'}name"
  rm -f "${'$'}tmp"
  echo "Đã cài ${'$'}name ${'$'}ver vào ${'$'}APP_PREFIX"
}

remove_one() {
  [ -f "${'$'}DB/installed/${'$'}1" ] || die "${'$'}1 chưa được cài"
  tail -n +2 "${'$'}DB/installed/${'$'}1" | while read -r f; do rm -f "${'$'}APP_PREFIX/${'$'}f"; done
  rm -f "${'$'}DB/installed/${'$'}1"
  echo "Đã gỡ ${'$'}1."
}

upgrade_all() {
  n=0
  for f in "${'$'}DB"/installed/*; do
    [ -f "${'$'}f" ] || continue
    name=${'$'}(basename "${'$'}f")
    e=${'$'}(entry "${'$'}name")
    [ -n "${'$'}e" ] || continue
    [ "${'$'}(head -n 1 "${'$'}f")" = "${'$'}(field "${'$'}e" 2)" ] && continue
    install_one "${'$'}name"
    n=${'$'}((n+1))
  done
  echo "Đã nâng cấp ${'$'}n gói."
}

usage() {
  echo "Dùng: spm update | upgrade | up | install <gói...> | remove <gói...> | list | search <từ khoá>"
  exit 1
}

cmd=${'$'}{1:-help}
if [ ${'$'}# -gt 0 ]; then shift; fi
case "${'$'}cmd" in
  update)  fetch index "${'$'}INDEX.tmp" || die "không tải được index"
           mv "${'$'}INDEX.tmp" "${'$'}INDEX"; echo "Đã cập nhật: ${'$'}(wc -l < "${'$'}INDEX") gói." ;;
  upgrade) need_index; upgrade_all ;;
  up)      fetch index "${'$'}INDEX.tmp" || die "không tải được index"
           mv "${'$'}INDEX.tmp" "${'$'}INDEX"; upgrade_all ;;
  install) need_index; [ ${'$'}# -gt 0 ] || usage; for p in "${'$'}@"; do install_one "${'$'}p"; done ;;
  remove)  [ ${'$'}# -gt 0 ] || usage; for p in "${'$'}@"; do remove_one "${'$'}p"; done ;;
  list)    for f in "${'$'}DB"/installed/*; do
             if [ -f "${'$'}f" ]; then echo "${'$'}(basename "${'$'}f") ${'$'}(head -n 1 "${'$'}f")"; fi
           done ;;
  search)  need_index; [ ${'$'}# -gt 0 ] || usage; grep -i "${'$'}1" "${'$'}INDEX" | cut -d'|' -f1,2 | tr '|' ' ' || true ;;
  *)       usage ;;
esac
""".trimIndent()

        val prefixSpm = File("$hardPrefix/bin/spm")
        prefixSpm.writeText(fallbackSpm)
        prefixSpm.setReadable(true, false)
        prefixSpm.setExecutable(true, false)
        extractAssetPath("$abi/spm", prefixSpm, executable = true)

        val indexFile = File("$hardPrefix/var/lib/spm/index")
        extractAssetPath("$abi/spm-index", indexFile, executable = false)
        if (!indexFile.exists()) {
            indexFile.writeText("busybox|1.36.1-1|busybox-1.36.1-1.tar.gz||\n")
        }

        // Tên file gói lấy từ cột 3 của index (CI: busybox-<ver>-1.tar.gz); asset trong APK là busybox-pkg.tar.gz.
        val busyboxPkgName = indexFile.readLines().map { it.split('|') }
            .firstOrNull { it.size >= 3 && it[0] == "busybox" }?.get(2) ?: "busybox-1.36.1-1.tar.gz"
        File("$hardPrefix/var/repo").mkdirs()
        extractAssetPath("$abi/busybox-pkg.tar.gz", File("$hardPrefix/var/repo/$busyboxPkgName"), executable = false)
        indexFile.copyTo(File("$hardPrefix/var/repo/index"), overwrite = true)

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
        val id = nextId++

        // Shell tương tác (mksh của Android) chạy trên PTY thật; ENV trỏ tới ~/.mkshrc.
        val session = TerminalSession(
            "/system/bin/sh",
            hardHome,
            arrayOf("sh"),
            buildEnv(),
            5000,
            sessionClient
        )

        val button = Button(this).apply {
            text = "sh $id"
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

        val tab = Tab(id, session, button)
        button.setOnClickListener { selectTab(tab) }
        button.setOnLongClickListener {
            confirmClose(tab)
            true
        }

        tabs.add(tab)
        tabStrip.addView(button)
        selectTab(tab)
    }

    private fun selectTab(tab: Tab) {
        current = tab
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
            .setTitle("Đóng sh ${tab.id}?")
            .setMessage("Tiến trình shell của phiên này sẽ bị dừng.")
            .setPositiveButton("Đóng") { _, _ -> closeTab(tab) }
            .setNegativeButton("Hủy", null)
            .show()
    }

    private fun closeTab(tab: Tab) {
        val idx = tabs.indexOf(tab)
        if (idx < 0) return
        tab.session.finishIfRunning()
        tabs.removeAt(idx)
        tabStrip.removeView(tab.button)
        if (tabs.isEmpty()) {
            // Luôn giữ ít nhất một phiên.
            current = null
            addSession()
        } else if (current === tab) {
            selectTab(tabs[minOf(idx, tabs.size - 1)])
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        tabs.forEach { it.session.finishIfRunning() }
        tabs.clear()
    }

    companion object {
        private const val MAX_SESSIONS = 8
    }
}
