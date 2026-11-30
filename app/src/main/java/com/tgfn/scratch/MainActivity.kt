package com.tgfn.scratch

import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.system.Os
import android.text.Editable
import android.text.Spanned
import android.text.TextWatcher
import android.text.style.BackgroundColorSpan
import android.text.style.ForegroundColorSpan
import android.text.style.StrikethroughSpan
import android.text.style.StyleSpan
import android.text.style.UnderlineSpan
import android.view.Gravity
import android.view.KeyEvent
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import java.io.BufferedWriter
import java.io.File
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

private val DEFAULT_FG = 0xFFF0F0F0.toInt()
private val DEFAULT_BG = 0xFF000000.toInt()

/**
 * Bảng 256 màu giống Termux (terminal-emulator/TerminalColorScheme, Apache 2.0):
 * 16 màu đầu, khối 6x6x6, rồi 24 mức xám.
 */
private val PALETTE: IntArray = IntArray(256).also { p ->
    val base = intArrayOf(
        0x000000, 0xCD0000, 0x00CD00, 0xCDCD00, 0x6495ED, 0xCD00CD, 0x00CDCD, 0xE5E5E5,
        0x7F7F7F, 0xFF0000, 0x00FF00, 0xFFFF00, 0x5C5CFF, 0xFF00FF, 0x00FFFF, 0xFFFFFF
    )
    val opaque = 0xFF000000.toInt()
    for (i in 0 until 16) p[i] = opaque or base[i]
    val lv = intArrayOf(0x00, 0x5F, 0x87, 0xAF, 0xD7, 0xFF)
    for (i in 16 until 232) {
        val n = i - 16
        p[i] = opaque or (lv[n / 36] shl 16) or (lv[(n / 6) % 6] shl 8) or lv[n % 6]
    }
    for (i in 232 until 256) {
        val g = 8 + (i - 232) * 10
        p[i] = opaque or (g shl 16) or (g shl 8) or g
    }
}

class MainActivity : AppCompatActivity() {

    /** Một phiên shell: tiến trình riêng + màn hình log riêng + một tab. */
    private class Session(
        val id: Int,
        val logView: TextView,
        val buf: Editable,
        val scrollView: ScrollView,
        val tab: Button
    ) {
        // Mỗi phiên có luồng ghi riêng để một phiên bị nghẽn không làm đơ các phiên khác.
        val executor: ExecutorService = Executors.newSingleThreadExecutor()
        val lock = Any()
        @Volatile var process: Process? = null
        @Volatile var writer: BufferedWriter? = null
        @Volatile var closed = false

        /** true nếu shell chạy qua libptyexec (có Ctrl+C thật, có màu). */
        @Volatile var pty = false
        @Volatile var rows = 24
        @Volatile var cols = 80

        // ---- Trạng thái "terminal" của log ----
        var lineStart = 0        // vị trí đầu dòng hiện tại trong buf
        var col = 0              // vị trí con trỏ trong dòng hiện tại
        var pending = ""         // chuỗi escape bị cắt giữa hai lần đọc
        var homed = false        // vừa nhận ESC[H, nên ESC[J kế tiếp là "xoá màn hình"

        // ---- Kiểu chữ hiện tại (SGR) ----
        var fgIdx = -1           // chỉ số bảng màu, -1 = mặc định
        var fgRgb = 0            // màu 24-bit (ARGB), 0 = không dùng
        var bgIdx = -1
        var bgRgb = 0
        var bold = false
        var dim = false
        var italic = false
        var underline = false
        var inverse = false
        var invisible = false
        var strike = false
    }

    private val sessions = mutableListOf<Session>()
    private var current: Session? = null
    private var nextId = 1
    private var abi = "arm64-v8a"

    private lateinit var contentHolder: FrameLayout
    private lateinit var tabStrip: LinearLayout
    private lateinit var tabScroll: HorizontalScrollView
    private lateinit var inputEdit: EditText
    private lateinit var ctrlBtn: Button

    // Nút CTRL giống Termux: chạm = bật cho một phím kế tiếp; nhấn giữ = khoá.
    private var ctrlActive = false
    private var ctrlLocked = false
    private var editingInternally = false

    private val history = ArrayList<String>()
    private var histPos = 0

    private val appPkg = "com.tgfn.scratch"
    private val hardPrefix = "/data/data/$appPkg/files/usr"
    private val hardRootfs = "/data/data/$appPkg/files/rootfs"
    private val hardHome = "/data/data/$appPkg/files/home"

    private val nativeLibDir: String
        get() = applicationInfo.nativeLibraryDir

    private val nativeBusyboxPath: String
        get() = "$nativeLibDir/libbusybox.so"

    /**
     * BusyBox chọn applet theo tên được gọi (argv[0]); tên "libbusybox.so" không phải applet nên báo
     * "applet not found". Symlink tên "busybox-native" (bắt đầu bằng "busybox") trỏ tới file native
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
            if (link.canonicalPath == target.canonicalPath) return
            link.delete()
            Os.symlink(nativeBusyboxPath, busyboxLinkPath)
        } catch (_: Exception) {
        }
    }

    private val ptyHelperPath: String
        get() = "$nativeLibDir/libptyexec.so"

    private fun Button.compact() {
        minWidth = 0
        minimumWidth = 0
        minHeight = 0
        minimumHeight = 0
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        abi = resolveSupportedAbi()
        bootstrapRootfsAndSpm(abi)

        // ---- Thanh tab phiên: [sh 1][sh 2]...  [+] ----
        contentHolder = FrameLayout(this).apply {
            setBackgroundColor(DEFAULT_BG)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        }

        tabStrip = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }

        tabScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(
                0,
                LinearLayout.LayoutParams.WRAP_CONTENT,
                1f
            )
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
            ).apply {
                leftMargin = 8
            }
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

        // ---- Thanh lệnh nhanh ----
        val quickBar = HorizontalScrollView(this).apply {
            setBackgroundColor(0xFF121212.toInt())
            setPadding(10, 6, 10, 6)
        }

        val quickRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }

        val colorDemo = """printf '\033[1mbold\033[0m \033[4munderline\033[0m \033[7minverse\033[0m\n'; """ +
            """for i in 0 1 2 3 4 5 6 7; do printf "\033[3${'$'}{i}m%s \033[9${'$'}{i}m%s \033[4${'$'}{i}m  \033[0m " ${'$'}i ${'$'}i; done; echo"""

        val quickCmds = listOf(
            "bb list" to "bb --list | tr '\n' ' '; echo",
            "spm update" to "spm update",
            "spm upgrade" to "spm upgrade",
            "spm list" to "spm list",
            "ls usr" to "ls -la \$PREFIX/bin \$PREFIX/var/lib/spm \$PREFIX/var/cache/spm",
            "colors" to colorDemo,
            "clear" to "__CLEAR__",
            "^C" to "__CTRL_C__",
            "^D" to "__CTRL_D__"
        )

        quickCmds.forEach { (label, cmd) ->
            val btn = Button(this).apply {
                text = label
                textSize = 11f
                isAllCaps = false
                // Nút không được giành focus của ô nhập lệnh.
                isFocusable = false
                typeface = Typeface.MONOSPACE
                setTextColor(0xFFE6EDF3.toInt())
                setBackgroundColor(0xFF21262D.toInt())
                val lp = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    rightMargin = 8
                }
                layoutParams = lp
                setOnClickListener {
                    val s = current
                    if (s != null) {
                        when (cmd) {
                            "__CLEAR__" -> clearLog(s)
                            "__CTRL_C__" -> interrupt(s)
                            "__CTRL_D__" -> sendEof(s)
                            else -> sendCommand(s, cmd)
                        }
                    }
                }
            }
            quickRow.addView(btn)
        }
        quickBar.addView(quickRow)

        // ---- Ô nhập lệnh ----
        val promptView = TextView(this).apply {
            text = "~ $ "
            textSize = 14f
            typeface = Typeface.MONOSPACE
            setTextColor(0xFF3FB950.toInt())
            gravity = Gravity.CENTER_VERTICAL
            setPadding(8, 0, 6, 0)
        }

        inputEdit = EditText(this).apply {
            hint = "command (vd: spm update, bb uname -a)..."
            textSize = 14f
            typeface = Typeface.MONOSPACE
            setTextColor(0xFFFFFFFF.toInt())
            setHintTextColor(0xFF6E7681.toInt())
            setBackgroundColor(0xFF0A0A0A.toInt())
            setPadding(12, 10, 12, 10)
            imeOptions = EditorInfo.IME_ACTION_SEND
            // Giống Termux: VISIBLE_PASSWORD + NO_SUGGESTIONS để bàn phím gửi từng phím thô
            // (không soạn từ), nhờ đó CTRL+phím bắt được đúng từng ký tự.
            inputType = EditorInfo.TYPE_CLASS_TEXT or
                EditorInfo.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD or
                EditorInfo.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            layoutParams = LinearLayout.LayoutParams(
                0,
                LinearLayout.LayoutParams.WRAP_CONTENT,
                1f
            )
        }

        ctrlBtn = Button(this).apply {
            text = "CTRL"
            textSize = 11f
            isAllCaps = false
            isFocusable = false
            typeface = Typeface.MONOSPACE
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                leftMargin = 8
            }
            setOnClickListener {
                // Chạm: bật/tắt. Tắt thì cũng bỏ khoá.
                ctrlActive = !ctrlActive
                if (!ctrlActive) ctrlLocked = false
                updateCtrlButton()
            }
            setOnLongClickListener {
                // Nhấn giữ: khoá (hoặc mở khoá) như nút CTRL của Termux.
                ctrlLocked = !ctrlActive
                ctrlActive = !ctrlActive
                updateCtrlButton()
                true
            }
        }
        updateCtrlButton()

        val runBtn = Button(this).apply {
            text = "⏎"
            textSize = 14f
            isFocusable = false
            typeface = Typeface.MONOSPACE
            setTextColor(0xFFFFFFFF.toInt())
            setBackgroundColor(0xFF1F6FEB.toInt())
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                leftMargin = 8
            }
            layoutParams = lp
        }

        val inputRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(0xFF0A0A0A.toInt())
            setPadding(8, 6, 8, 10)
            addView(promptView)
            addView(inputEdit)
            addView(ctrlBtn)
            addView(runBtn)
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(DEFAULT_BG)
            setPadding(0, 48, 0, 0)
            addView(tabBar)
            addView(contentHolder)
            addView(quickBar)
            addView(inputRow)
        }

        setContentView(root)

        runBtn.setOnClickListener { submitInput() }
        inputEdit.setOnEditorActionListener { _, actionId, _ ->
            if (actionId == EditorInfo.IME_ACTION_SEND || actionId == EditorInfo.IME_ACTION_DONE) {
                submitInput()
                true
            } else {
                false
            }
        }

        // Khi CTRL đang bật, ký tự vừa gõ trên bàn phím ảo không chèn vào ô nhập mà
        // chuyển thành phím điều khiển tương ứng (CTRL + C = ^C...).
        inputEdit.addTextChangedListener(object : TextWatcher {
            private var pend = false
            private var pendStart = 0
            private var pendCount = 0

            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}

            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                if (ctrlActive && !editingInternally && count > 0) {
                    pend = true
                    pendStart = start
                    pendCount = count
                }
            }

            override fun afterTextChanged(e: Editable?) {
                if (!pend || e == null) return
                pend = false
                if (pendStart >= e.length) return
                val code = ctrlCodeFor(e[pendStart].code)
                readCtrl() // dùng một lần (trừ khi đang khoá)
                if (code < 0) return // không có phím điều khiển tương ứng: để ký tự nguyên
                editingInternally = true
                try {
                    e.delete(pendStart, minOf(e.length, pendStart + pendCount))
                    applyCtrlCode(code)
                } finally {
                    editingInternally = false
                }
            }
        })

        addSession()
    }

    // ------------------------------------------------------------------
    // Nhập liệu, CTRL
    // ------------------------------------------------------------------

    /** Gửi dòng đang nhập tới phiên hiện tại, giữ nguyên focus ở ô nhập để gõ tiếp. */
    private fun submitInput() {
        val s = current ?: return
        val cmd = inputEdit.text.toString()
        if (cmd.isBlank()) return
        if (history.isEmpty() || history[history.size - 1] != cmd) history.add(cmd)
        if (history.size > 200) history.removeAt(0)
        histPos = history.size
        inputEdit.text.clear()
        inputEdit.requestFocus()
        when (cmd.trim()) {
            // `clear` gõ tay phải xoá log của app (sh Android không có terminal để hiểu nó).
            "clear", "cls" -> clearLog(s)
            else -> sendCommand(s, cmd)
        }
    }

    private fun updateCtrlButton() {
        val bg: Int
        val fg: Int
        when {
            ctrlLocked -> { bg = 0xFFF85149.toInt(); fg = 0xFFFFFFFF.toInt() }
            ctrlActive -> { bg = 0xFFD29922.toInt(); fg = 0xFF000000.toInt() }
            else -> { bg = 0xFF21262D.toInt(); fg = 0xFFE6EDF3.toInt() }
        }
        ctrlBtn.setBackgroundColor(bg)
        ctrlBtn.setTextColor(fg)
        ctrlBtn.text = if (ctrlLocked) "CTRL*" else "CTRL"
    }

    /** Đọc trạng thái CTRL; tự tắt sau khi dùng trừ khi đang khoá (giống Termux). */
    private fun readCtrl(): Boolean {
        if (!ctrlActive) return false
        if (!ctrlLocked) {
            ctrlActive = false
            updateCtrlButton()
        }
        return true
    }

    /** Bảng ánh xạ phím + CTRL -> mã điều khiển, y hệt TerminalView.inputCodePoint của Termux. */
    private fun ctrlCodeFor(cp: Int): Int = when {
        cp >= 'a'.code && cp <= 'z'.code -> cp - 'a'.code + 1
        cp >= 'A'.code && cp <= 'Z'.code -> cp - 'A'.code + 1
        cp == ' '.code || cp == '2'.code -> 0
        cp == '['.code || cp == '3'.code -> 27
        cp == '\\'.code || cp == '4'.code -> 28
        cp == ']'.code || cp == '5'.code -> 29
        cp == '^'.code || cp == '6'.code -> 30
        cp == '_'.code || cp == '7'.code || cp == '/'.code -> 31
        cp == '8'.code -> 127
        else -> -1
    }

    private fun inputCursor(): Int {
        val sel = inputEdit.selectionStart
        return if (sel < 0) inputEdit.text.length else sel
    }

    private fun setInput(text: String) {
        editingInternally = true
        try {
            inputEdit.setText(text)
            inputEdit.setSelection(inputEdit.text.length)
        } finally {
            editingInternally = false
        }
    }

    /** Thực hiện một phím điều khiển: lên shell (^C, ^D) hoặc lên ô nhập/log (kiểu readline). */
    private fun applyCtrlCode(code: Int) {
        val s = current ?: return
        val e = inputEdit.text
        when (code) {
            3 -> {                                   // ^C: ngắt lệnh, bỏ dòng đang gõ
                interrupt(s)
                e.clear()
            }
            4 -> sendEof(s)                          // ^D: EOF
            12 -> clearLog(s)                        // ^L: xoá màn hình
            1 -> inputEdit.setSelection(0)           // ^A: đầu dòng
            5 -> inputEdit.setSelection(e.length)    // ^E: cuối dòng
            2 -> inputEdit.setSelection(maxOf(0, inputCursor() - 1))              // ^B
            6 -> inputEdit.setSelection(minOf(e.length, inputCursor() + 1))       // ^F
            21 -> e.delete(0, inputCursor())         // ^U: xoá tới đầu dòng
            11 -> e.delete(inputCursor(), e.length)  // ^K: xoá tới cuối dòng
            23 -> {                                  // ^W: xoá từ phía trước
                val pos = inputCursor()
                var i = pos
                while (i > 0 && e[i - 1] == ' ') i--
                while (i > 0 && e[i - 1] != ' ') i--
                e.delete(i, pos)
            }
            8, 127 -> {                              // ^H / DEL: xoá lùi một ký tự
                val pos = inputCursor()
                if (pos > 0) e.delete(pos - 1, pos)
            }
            10, 13 -> submitInput()                  // ^J / ^M: Enter
            16 -> {                                  // ^P: lệnh trước
                if (histPos > 0) {
                    histPos--
                    setInput(history[histPos])
                }
            }
            14 -> {                                  // ^N: lệnh sau
                if (histPos < history.size - 1) {
                    histPos++
                    setInput(history[histPos])
                } else {
                    histPos = history.size
                    setInput("")
                }
            }
            26 -> note(s, "^Z: không hỗ trợ (shell không có job control, dùng ^C để dừng lệnh)")
            else -> {}
        }
    }

    /** Phím cứng: Ctrl + chữ cái. Chỉ chặn các phím mình xử lý, để Ctrl+V/X... của hệ thống chạy bình thường. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && event.isCtrlPressed) {
            val kc = event.keyCode
            if (kc >= KeyEvent.KEYCODE_A && kc <= KeyEvent.KEYCODE_Z) {
                val code = kc - KeyEvent.KEYCODE_A + 1
                val sel = current?.logView?.hasSelection() == true
                if (code in HANDLED_CTRL && !(code == 3 && sel)) {
                    editingInternally = true
                    try {
                        applyCtrlCode(code)
                    } finally {
                        editingInternally = false
                    }
                    return true
                }
            }
        }
        return super.dispatchKeyEvent(event)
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
        if (sessions.size >= MAX_SESSIONS) {
            Toast.makeText(this, "Tối đa $MAX_SESSIONS phiên", Toast.LENGTH_SHORT).show()
            return
        }
        val id = nextId++

        val welcome = buildString {
            append("Welcome to tgfn scratch (Termux native runner)!\n\n")
            append("SESSION    : sh $id\n")
            append("ABI        : $abi\n")
            append("NATIVE_LIB : $nativeLibDir\n")
            append("BUSYBOX    : $nativeBusyboxPath\n")
            append("PREFIX     : $hardPrefix\n")
            append("ROOTFS     : $hardRootfs\n")
            append("HOME       : $hardHome\n")
            append("CTRL       : chạm nút CTRL rồi bấm 1 phím (vd c = ^C); giữ để khoá\n")
            append("--------------------------------------------------\n")
        }

        val logView = TextView(this).apply {
            textSize = 13f
            typeface = Typeface.MONOSPACE
            setTextColor(DEFAULT_FG)
            setLineSpacing(4f, 1.15f)
            // setTextIsSelectable đặt lại kiểu bộ đệm, nên phải gọi trước setText(EDITABLE).
            setTextIsSelectable(true)
            setPadding(16, 16, 16, 24)
            setText(welcome, TextView.BufferType.EDITABLE)
        }
        // Log là một Editable để bộ render ANSI sửa tại chỗ (xoá/ghi đè/gán màu).
        val buf = logView.editableText

        val scroll = ScrollView(this).apply {
            setBackgroundColor(DEFAULT_BG)
            isFillViewport = true
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
            addView(logView)
        }

        // Tự cuộn xuống cuối mỗi khi log dài thêm. Không dùng fullScroll(FOCUS_DOWN):
        // hàm đó chuyển focus khỏi ô nhập lệnh (nguyên nhân phải chạm lại để gõ tiếp).
        logView.addOnLayoutChangeListener { _, _, top, _, bottom, _, oldTop, _, oldBottom ->
            if (bottom - top != oldBottom - oldTop) {
                scroll.scrollTo(0, bottom)
            }
        }

        val tab = Button(this).apply {
            text = "sh $id"
            textSize = 12f
            isAllCaps = false
            isFocusable = false
            typeface = Typeface.MONOSPACE
            compact()
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                rightMargin = 6
            }
        }

        val s = Session(id, logView, buf, scroll, tab)
        s.lineStart = buf.length

        // Báo kích thước cửa sổ (hàng x cột) cho PTY mỗi khi khung log đổi cỡ (xoay màn hình, bàn phím...).
        scroll.addOnLayoutChangeListener { v, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom ->
            if (right - left != oldRight - oldLeft || bottom - top != oldBottom - oldTop) {
                updateWinSize(s)
            }
        }

        tab.setOnClickListener { selectSession(s) }
        tab.setOnLongClickListener {
            confirmClose(s)
            true
        }

        sessions.add(s)
        tabStrip.addView(tab)
        startShell(s)
        selectSession(s)
    }

    private fun updateWinSize(s: Session) {
        val charW = s.logView.paint.measureText("M")
        val lineH = s.logView.lineHeight
        if (charW <= 0f || lineH <= 0) return
        val w = s.scrollView.width - s.logView.paddingLeft - s.logView.paddingRight
        val h = s.scrollView.height - s.logView.paddingTop - s.logView.paddingBottom
        if (w <= 0 || h <= 0) return
        val c = maxOf(20, (w / charW).toInt())
        val r = maxOf(5, h / lineH)
        if (c == s.cols && r == s.rows) return
        s.cols = c
        s.rows = r
        if (s.pty) enqueue(s, null, "\u0000W$r;$c;")
    }

    private fun selectSession(s: Session) {
        current = s
        contentHolder.removeAllViews()
        contentHolder.addView(s.scrollView)
        sessions.forEach { styleTab(it, it === s) }
        tabScroll.post { tabScroll.smoothScrollTo(s.tab.left, 0) }
        s.scrollView.post { s.scrollView.scrollTo(0, s.logView.bottom) }
    }

    private fun styleTab(s: Session, selected: Boolean) {
        s.tab.setBackgroundColor(if (selected) 0xFF1F6FEB.toInt() else 0xFF21262D.toInt())
        s.tab.setTextColor(if (selected) 0xFFFFFFFF.toInt() else 0xFF8B949E.toInt())
    }

    private fun confirmClose(s: Session) {
        AlertDialog.Builder(this)
            .setTitle("Đóng sh ${s.id}?")
            .setMessage("Tiến trình shell của phiên này sẽ bị dừng.")
            .setPositiveButton("Đóng") { _, _ -> closeSession(s) }
            .setNegativeButton("Hủy", null)
            .show()
    }

    private fun closeSession(s: Session) {
        val idx = sessions.indexOf(s)
        if (idx < 0) return
        destroySession(s)
        sessions.removeAt(idx)
        tabStrip.removeView(s.tab)
        if (sessions.isEmpty()) {
            // Luôn giữ ít nhất một phiên.
            addSession()
        } else if (current === s) {
            selectSession(sessions[minOf(idx, sessions.size - 1)])
        }
    }

    private fun destroySession(s: Session) {
        s.closed = true
        s.executor.shutdownNow()
        // Làm ở luồng nền: đóng pipe có thể phải chờ khoá nếu đang kẹt ghi.
        Thread({
            try {
                s.process?.destroy()
            } catch (_: Exception) {
            }
            try {
                synchronized(s.lock) {
                    s.writer?.close()
                    s.writer = null
                }
            } catch (_: Exception) {
            }
        }, "scratch-close-${s.id}").start()
    }

    // ------------------------------------------------------------------
    // Log: bộ render ANSI mini (chạy trên luồng UI)
    // ------------------------------------------------------------------

    private fun clearLog(s: Session) {
        s.buf.clear()
        s.lineStart = 0
        s.col = 0
        s.pending = ""
        s.homed = false
        s.scrollView.scrollTo(0, 0)
    }

    /** Ghi một dòng thông báo của app (màu vàng) vào log. */
    private fun note(s: Session, msg: String) {
        appendLog(s, "\r\n\u001B[33m$msg\u001B[0m\r\n")
    }

    /** Đưa output của shell vào log: hiểu \n \r \b \t, màu/kiểu SGR, xoá màn hình/dòng, dịch con trỏ. */
    private fun appendLog(s: Session, raw: String) {
        val t = if (s.pending.isEmpty()) raw else s.pending + raw
        s.pending = ""
        val n = t.length
        var i = 0
        val run = StringBuilder()
        while (i < n) {
            val c = t[i]
            if (c == '\u001B') {
                if (run.isNotEmpty()) {
                    putText(s, run.toString())
                    run.setLength(0)
                }
                val next = escape(s, t, i)
                if (next < 0) {
                    // Chuỗi escape chưa đủ: giữ lại, đợi lần đọc sau.
                    s.pending = t.substring(i)
                    i = n
                } else {
                    i = next
                }
                continue
            }
            if (c >= ' ' && c != '\u007F') {
                run.append(c)
                i++
                continue
            }
            if (run.isNotEmpty()) {
                putText(s, run.toString())
                run.setLength(0)
            }
            when (c) {
                '\n' -> {
                    s.buf.append("\n")
                    s.lineStart = s.buf.length
                    s.col = 0
                }
                '\r' -> s.col = 0
                '\b' -> if (s.col > 0) s.col--
                '\t' -> putText(s, " ".repeat(8 - s.col % 8))
                else -> {} // BEL và các mã điều khiển khác: bỏ qua
            }
            i++
        }
        if (run.isNotEmpty()) putText(s, run.toString())
        trimLog(s)
    }

    /** Xử lý một chuỗi bắt đầu bằng ESC tại t[i]; trả về vị trí kế tiếp, hoặc -1 nếu chuỗi chưa đủ. */
    private fun escape(s: Session, t: String, i: Int): Int {
        val n = t.length
        if (i + 1 >= n) return -1
        when (t[i + 1]) {
            '[' -> {
                var j = i + 2
                while (j < n && (t[j].code < 0x40 || t[j].code > 0x7E)) j++
                if (j >= n) return if (n - i > 256) n else -1
                csi(s, t.substring(i + 2, j), t[j])
                return j + 1
            }
            ']' -> {
                var j = i + 2
                while (j < n) {
                    val ch = t[j]
                    if (ch == '\u0007') return j + 1
                    if (ch == '\u001B') {
                        if (j + 1 >= n) return -1
                        return if (t[j + 1] == '\\') j + 2 else j
                    }
                    j++
                }
                return if (n - i > 1024) n else -1
            }
            '(', ')', '*', '+', '#' -> return if (i + 2 >= n) -1 else i + 3
            else -> return i + 2
        }
    }

    private fun csi(s: Session, params: String, fin: Char) {
        val wasHomed = s.homed // ESC[H ngay trước ESC[J nghĩa là "xoá cả màn hình"
        if (fin != 'H' && fin != 'f') s.homed = false
        val first = params.firstOrNull()
        if (first == '?' || first == '>' || first == '=' || first == '<' ||
            params.any { it.code in 0x20..0x2F }
        ) return // chế độ riêng / có ký tự trung gian: không hỗ trợ
        val nums = if (params.isEmpty()) emptyList()
        else params.split(';', ':').map { it.toIntOrNull() }
        val a0 = nums.getOrNull(0)
        val lineEnd = s.buf.length
        when (fin) {
            'm' -> sgr(s, nums)
            'J' -> when (a0 ?: 0) {
                2, 3 -> clearLog(s)
                0 -> if (wasHomed) clearLog(s) else {
                    val pos = minOf(s.lineStart + s.col, lineEnd)
                    s.buf.delete(pos, lineEnd)
                }
                else -> {}
            }
            'H', 'f' -> {
                s.homed = true
                s.col = 0
            }
            'K' -> {
                val pos = minOf(s.lineStart + s.col, lineEnd)
                when (a0 ?: 0) {
                    0 -> s.buf.delete(pos, lineEnd)
                    1 -> {
                        val e = minOf(pos + 1, lineEnd)
                        if (e > s.lineStart) s.buf.replace(s.lineStart, e, " ".repeat(e - s.lineStart))
                    }
                    2 -> {
                        s.buf.delete(s.lineStart, lineEnd)
                        s.col = 0
                    }
                }
            }
            'C' -> s.col += maxOf(1, a0 ?: 1)
            'D' -> s.col = maxOf(0, s.col - maxOf(1, a0 ?: 1))
            'G' -> s.col = maxOf(0, (a0 ?: 1) - 1)
            else -> {} // A, B, h, l, r... bỏ qua
        }
        if (s.col > 2000) s.col = 2000
    }

    private fun sgr(s: Session, nums: List<Int?>) {
        if (nums.isEmpty()) {
            resetStyle(s)
            return
        }
        var k = 0
        while (k < nums.size) {
            val p = nums[k] ?: 0
            when {
                p == 0 -> resetStyle(s)
                p == 1 -> s.bold = true
                p == 2 -> s.dim = true
                p == 3 -> s.italic = true
                p == 4 -> s.underline = true
                p == 7 -> s.inverse = true
                p == 8 -> s.invisible = true
                p == 9 -> s.strike = true
                p == 22 -> { s.bold = false; s.dim = false }
                p == 23 -> s.italic = false
                p == 24 -> s.underline = false
                p == 27 -> s.inverse = false
                p == 28 -> s.invisible = false
                p == 29 -> s.strike = false
                p in 30..37 -> { s.fgIdx = p - 30; s.fgRgb = 0 }
                p == 39 -> { s.fgIdx = -1; s.fgRgb = 0 }
                p in 40..47 -> { s.bgIdx = p - 40; s.bgRgb = 0 }
                p == 49 -> { s.bgIdx = -1; s.bgRgb = 0 }
                p in 90..97 -> { s.fgIdx = p - 90 + 8; s.fgRgb = 0 }
                p in 100..107 -> { s.bgIdx = p - 100 + 8; s.bgRgb = 0 }
                p == 38 || p == 48 -> {
                    val mode = nums.getOrNull(k + 1)
                    if (mode == 5) {
                        val idx = nums.getOrNull(k + 2)
                        if (idx != null && idx in 0..255) {
                            if (p == 38) { s.fgIdx = idx; s.fgRgb = 0 } else { s.bgIdx = idx; s.bgRgb = 0 }
                        }
                        k += 2
                    } else if (mode == 2) {
                        val r = (nums.getOrNull(k + 2) ?: 0) and 0xFF
                        val g = (nums.getOrNull(k + 3) ?: 0) and 0xFF
                        val b = (nums.getOrNull(k + 4) ?: 0) and 0xFF
                        val rgb = 0xFF000000.toInt() or (r shl 16) or (g shl 8) or b
                        if (p == 38) { s.fgRgb = rgb; s.fgIdx = -1 } else { s.bgRgb = rgb; s.bgIdx = -1 }
                        k += 4
                    }
                }
                else -> {}
            }
            k++
        }
    }

    private fun resetStyle(s: Session) {
        s.fgIdx = -1; s.fgRgb = 0
        s.bgIdx = -1; s.bgRgb = 0
        s.bold = false; s.dim = false; s.italic = false; s.underline = false
        s.inverse = false; s.invisible = false; s.strike = false
    }

    /** Ghi chuỗi (chỉ ký tự in được) tại con trỏ: nối vào cuối hoặc ghi đè, rồi gán kiểu hiện tại. */
    private fun putText(s: Session, text: String) {
        if (text.isEmpty()) return
        val b = s.buf
        val lineLen = b.length - s.lineStart
        if (s.col > lineLen) {
            b.append(" ".repeat(s.col - lineLen))
        }
        val pos = s.lineStart + s.col
        val start: Int
        if (pos >= b.length) {
            start = b.length
            b.append(text)
        } else {
            start = pos
            b.replace(pos, minOf(pos + text.length, b.length), text)
        }
        s.col += text.length
        applySpans(s, start, start + text.length)
    }

    private fun applySpans(s: Session, start: Int, end: Int) {
        var fg = when {
            s.fgRgb != 0 -> s.fgRgb
            s.fgIdx >= 0 -> PALETTE[if (s.bold && s.fgIdx < 8) s.fgIdx + 8 else s.fgIdx]
            else -> DEFAULT_FG
        }
        var bg = when {
            s.bgRgb != 0 -> s.bgRgb
            s.bgIdx >= 0 -> PALETTE[s.bgIdx]
            else -> 0
        }
        if (s.inverse) {
            val nf = if (bg != 0) bg else DEFAULT_BG
            bg = fg
            fg = nf
        }
        if (s.dim) fg = (fg and 0x00FFFFFF) or 0xA0000000.toInt()
        if (s.invisible) fg = if (bg != 0) bg else DEFAULT_BG
        val fl = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
        val b = s.buf
        if (fg != DEFAULT_FG) b.setSpan(ForegroundColorSpan(fg), start, end, fl)
        if (bg != 0) b.setSpan(BackgroundColorSpan(bg), start, end, fl)
        if (s.bold && s.italic) b.setSpan(StyleSpan(Typeface.BOLD_ITALIC), start, end, fl)
        else if (s.bold) b.setSpan(StyleSpan(Typeface.BOLD), start, end, fl)
        else if (s.italic) b.setSpan(StyleSpan(Typeface.ITALIC), start, end, fl)
        if (s.underline) b.setSpan(UnderlineSpan(), start, end, fl)
        if (s.strike) b.setSpan(StrikethroughSpan(), start, end, fl)
    }

    /** Giữ log không phình mãi: quá 200k ký tự thì cắt bớt phần đầu (ở ranh giới dòng). */
    private fun trimLog(s: Session) {
        val b = s.buf
        if (b.length <= MAX_LOG_CHARS) return
        var cut = b.length - KEEP_LOG_CHARS
        if (cut > s.lineStart) cut = s.lineStart
        while (cut > 0 && cut < s.lineStart && b[cut - 1] != '\n') cut++
        if (cut <= 0) return
        b.delete(0, cut)
        s.lineStart -= cut
    }

    // ------------------------------------------------------------------
    // Shell
    // ------------------------------------------------------------------

    private fun startShell(s: Session) {
        Thread({
            try {
                ensureBusyboxLink()
                val usePty = File(ptyHelperPath).canExecute()
                val cmd = ArrayList<String>()
                if (usePty) {
                    cmd.add(ptyHelperPath)
                    cmd.add("-r"); cmd.add(s.rows.toString())
                    cmd.add("-c"); cmd.add(s.cols.toString())
                    cmd.add("--")
                }
                cmd.add("/system/bin/sh")
                cmd.add("-")
                s.pty = usePty

                val pb = ProcessBuilder(cmd)
                pb.redirectErrorStream(true)
                pb.directory(File(hardHome))

                val env = pb.environment()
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

                val proc = pb.start()
                if (s.closed) {
                    // Phiên bị đóng trong lúc đang khởi động.
                    proc.destroy()
                } else {
                    s.process = proc
                    val bw = BufferedWriter(OutputStreamWriter(proc.outputStream))

                    // Shell chạy không tương tác nên SIGINT sẽ giết nó; `trap ':' INT` để shell
                    // sống sót, còn lệnh đang chạy (con của shell) vẫn nhận SIGINT và dừng.
                    if (usePty) {
                        bw.write("trap ':' INT")
                        bw.newLine()
                    }
                    // Định nghĩa hàm trước, rồi mới công bố writer để lệnh của người dùng không chen vào giữa.
                    bw.write(
                        """
                        bb() {
                          if [ -x "$busyboxLinkPath" ]; then
                            "$busyboxLinkPath" "${'$'}@"
                          else
                            sh "$hardPrefix/bin/busybox" "${'$'}@"
                          fi
                        }
                        spm() {
                          sh "$hardPrefix/bin/spm" "${'$'}@"
                        }
                        """.trimIndent()
                    )
                    bw.newLine()
                    bw.flush()
                    synchronized(s.lock) {
                        s.writer = bw
                    }
                    // Kích thước có thể đã đổi trong lúc khởi động.
                    runOnUiThread { if (!s.closed) updateWinSize(s) }

                    InputStreamReader(proc.inputStream).use { reader ->
                        val buf = CharArray(4096)
                        while (true) {
                            val n = reader.read(buf)
                            if (n < 0) break
                            val chunk = String(buf, 0, n)
                            runOnUiThread {
                                if (!s.closed) appendLog(s, chunk)
                            }
                        }
                    }

                    val exitCode = proc.waitFor()
                    runOnUiThread {
                        if (!s.closed) appendLog(s, "\r\n[Process exited with code $exitCode]\r\n")
                    }
                }
            } catch (e: Exception) {
                runOnUiThread {
                    if (!s.closed) appendLog(s, "\r\n[Shell error: ${e.message}]\r\n")
                }
            }
        }, "scratch-shell-io-${s.id}").start()
    }

    /** Xếp một đoạn dữ liệu vào luồng ghi của phiên (đúng thứ tự); echo (nếu có) in ra log ngay trước đó. */
    private fun enqueue(s: Session, echo: String?, payload: String) {
        try {
            s.executor.execute {
                try {
                    val outWriter = synchronized(s.lock) { s.writer }
                    if (outWriter == null) {
                        if (echo != null) {
                            runOnUiThread {
                                if (!s.closed) appendLog(s, "[Shell chưa sẵn sàng]\r\n")
                            }
                        }
                    } else {
                        if (echo != null) {
                            runOnUiThread {
                                if (!s.closed) appendLog(s, echo)
                            }
                        }
                        synchronized(s.lock) {
                            outWriter.write(payload)
                            outWriter.flush()
                        }
                    }
                } catch (e: Exception) {
                    runOnUiThread {
                        if (!s.closed) appendLog(s, "[Send error: ${e.message}]\r\n")
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            // Phiên đã đóng.
        }
    }

    private fun sendCommand(s: Session, cmd: String) {
        // Khung điều khiển của ptyexec bắt đầu bằng NUL, nên NUL trong lệnh phải nhân đôi.
        val body = if (s.pty) cmd.replace("\u0000", "\u0000\u0000") else cmd
        enqueue(s, "\u001B[32m~ $\u001B[0m $cmd\r\n", body + "\n")
    }

    /** Ctrl+C thật: ghi byte 0x03 vào PTY, line discipline gửi SIGINT cho lệnh đang chạy. */
    private fun interrupt(s: Session) {
        if (!s.pty) {
            note(s, "^C: không khả dụng (thiếu libptyexec.so, shell chạy không có terminal)")
            return
        }
        enqueue(s, "\u001B[31m^C\u001B[0m\r\n", "\u0000C\u0003")
    }

    /** Ctrl+D: EOF cho stdin của shell (shell sẽ thoát, phiên kết thúc). */
    private fun sendEof(s: Session) {
        if (s.pty) {
            enqueue(s, "\u001B[31m^D\u001B[0m\r\n", "\u0000D")
        } else {
            val w = synchronized(s.lock) { s.writer }
            Thread({
                try {
                    synchronized(s.lock) { w?.close() }
                } catch (_: Exception) {
                }
            }, "scratch-eof-${s.id}").start()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        sessions.forEach { destroySession(it) }
        sessions.clear()
    }

    companion object {
        private const val MAX_SESSIONS = 8
        private const val MAX_LOG_CHARS = 200_000
        private const val KEEP_LOG_CHARS = 120_000

        /** Các mã Ctrl+chữ mà phím cứng được chuyển thành thao tác terminal. */
        private val HANDLED_CTRL = setOf(1, 2, 3, 4, 5, 6, 8, 10, 11, 12, 14, 16, 21, 23, 26)
    }
}
