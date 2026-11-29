package com.tgfn.scratch

import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.view.Gravity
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

class MainActivity : AppCompatActivity() {

    /** Một phiên shell: tiến trình sh riêng + màn hình log riêng + một tab. */
    private class Session(
        val id: Int,
        val logView: TextView,
        val scrollView: ScrollView,
        val tab: Button
    ) {
        // Mỗi phiên có luồng ghi riêng để một phiên bị nghẽn không làm đơ các phiên khác.
        val executor: ExecutorService = Executors.newSingleThreadExecutor()
        val lock = Any()
        @Volatile var process: Process? = null
        @Volatile var writer: BufferedWriter? = null
        @Volatile var closed = false
    }

    private val sessions = mutableListOf<Session>()
    private var current: Session? = null
    private var nextId = 1
    private var abi = "arm64-v8a"

    private lateinit var contentHolder: FrameLayout
    private lateinit var tabStrip: LinearLayout
    private lateinit var tabScroll: HorizontalScrollView
    private lateinit var inputEdit: EditText

    // Chuỗi escape "xoá màn hình" (vd: `bb clear` in ESC[H ESC[J) và các chuỗi CSI khác.
    private val clearSeq = Regex("\u001B\\[[0-3]?J")
    private val csiSeq = Regex("\u001B\\[[0-9;?]*[ -/]*[@-~]")

    private val appPkg = "com.tgfn.scratch"
    private val hardPrefix = "/data/data/$appPkg/files/usr"
    private val hardRootfs = "/data/data/$appPkg/files/rootfs"
    private val hardHome = "/data/data/$appPkg/files/home"

    private val nativeLibDir: String
        get() = applicationInfo.nativeLibraryDir

    private val nativeBusyboxPath: String
        get() = "$nativeLibDir/libbusybox.so"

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
            setBackgroundColor(0xFF000000.toInt())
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

        val quickCmds = listOf(
            "bb list" to "bb --list | tr '\n' ' '; echo",
            "spm update" to "spm update",
            "spm upgrade" to "spm upgrade",
            "spm list" to "spm list",
            "ls usr" to "ls -la \$PREFIX/bin \$PREFIX/var/lib/spm \$PREFIX/var/cache/spm",
            "clear" to "__CLEAR__",
            "^C" to "__CTRL_C__"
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
                            "__CTRL_C__" -> sendInterrupt(s)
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
            inputType = EditorInfo.TYPE_CLASS_TEXT or EditorInfo.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            layoutParams = LinearLayout.LayoutParams(
                0,
                LinearLayout.LayoutParams.WRAP_CONTENT,
                1f
            )
        }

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
            addView(runBtn)
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xFF000000.toInt())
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

        addSession()
    }

    /** Gửi dòng đang nhập tới phiên hiện tại, giữ nguyên focus ở ô nhập để gõ tiếp. */
    private fun submitInput() {
        val s = current ?: return
        val cmd = inputEdit.text.toString()
        if (cmd.isBlank()) return
        inputEdit.text.clear()
        inputEdit.requestFocus()
        when (cmd.trim()) {
            // `clear` gõ tay phải xoá log của app (sh Android không có terminal để hiểu nó).
            "clear", "cls" -> clearLog(s)
            else -> sendCommand(s, cmd)
        }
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
            indexFile.writeText("busybox|1.36.1-1|busybox_1.36.1-1_arm64.deb||\n")
        }

        val cachedPkg = File("$hardPrefix/var/cache/spm/busybox_1.36.1-1_arm64.deb")
        extractAssetPath("$abi/busybox-pkg.deb", cachedPkg, executable = false)
        if (cachedPkg.exists()) {
            cachedPkg.copyTo(File("$hardPrefix/var/repo/busybox_1.36.1-1_arm64.deb"), overwrite = true)
        }
        if (indexFile.exists()) {
            indexFile.copyTo(File("$hardPrefix/var/repo/index"), overwrite = true)
        }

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

        val logView = TextView(this).apply {
            text = buildString {
                append("Welcome to tgfn scratch (Termux native runner)!\n\n")
                append("SESSION    : sh $id\n")
                append("ABI        : $abi\n")
                append("NATIVE_LIB : $nativeLibDir\n")
                append("BUSYBOX    : $nativeBusyboxPath\n")
                append("PREFIX     : $hardPrefix\n")
                append("ROOTFS     : $hardRootfs\n")
                append("HOME       : $hardHome\n")
                append("--------------------------------------------------\n")
            }
            textSize = 13f
            typeface = Typeface.MONOSPACE
            setTextColor(0xFFF0F0F0.toInt())
            setLineSpacing(4f, 1.15f)
            setTextIsSelectable(true)
            setPadding(16, 16, 16, 24)
        }

        val scroll = ScrollView(this).apply {
            setBackgroundColor(0xFF000000.toInt())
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

        val s = Session(id, logView, scroll, tab)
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
    // Log
    // ------------------------------------------------------------------

    private fun clearLog(s: Session) {
        s.logView.text = ""
        s.scrollView.scrollTo(0, 0)
    }

    /** Thêm text vào log của phiên (gọi trên luồng UI). Hiểu lệnh xoá màn hình, bỏ các escape khác. */
    private fun appendLog(s: Session, raw: String) {
        var text = raw
        val lastClear = clearSeq.findAll(text).lastOrNull()
        if (lastClear != null) {
            s.logView.text = ""
            text = text.substring(lastClear.range.last + 1)
        }
        text = csiSeq.replace(text, "")
        if (text.isNotEmpty()) {
            s.logView.append(text)
        }
    }

    // ------------------------------------------------------------------
    // Shell
    // ------------------------------------------------------------------

    private fun startShell(s: Session) {
        Thread({
            try {
                val pb = ProcessBuilder("/system/bin/sh", "-")
                pb.redirectErrorStream(true)
                pb.directory(File(hardHome))

                val env = pb.environment()
                env["PREFIX"] = hardPrefix
                env["ROOTFS"] = hardRootfs
                env["HOME"] = hardHome
                env["TMPDIR"] = "$hardPrefix/tmp"
                env["NATIVE_LIB"] = nativeLibDir
                env["BUSYBOX_BIN"] = nativeBusyboxPath
                env["PATH"] = "$hardPrefix/bin:$hardPrefix/sbin:/system/bin:/system/xbin"
                env["LD_LIBRARY_PATH"] = "$nativeLibDir:$hardPrefix/lib"
                env["TERM"] = "xterm-256color"

                val proc = pb.start()
                // Gán trước rồi mới kiểm tra closed, để destroySession luôn dừng được tiến trình này.
                s.process = proc
                if (s.closed) {
                    // Phiên bị đóng trong lúc đang khởi động.
                    proc.destroy()
                } else {
                    val bw = BufferedWriter(OutputStreamWriter(proc.outputStream))

                    // Định nghĩa hàm trước, rồi mới công bố writer để lệnh của người dùng không chen vào giữa.
                    bw.write(
                        """
                        bb() {
                          if [ -x "$nativeBusyboxPath" ]; then
                            "$nativeBusyboxPath" "${'$'}@"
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
                        if (!s.closed) appendLog(s, "\n[Process exited with code $exitCode]\n")
                    }
                }
            } catch (e: Exception) {
                runOnUiThread {
                    if (!s.closed) appendLog(s, "\n[Shell error: ${e.message}]\n")
                }
            }
        }, "scratch-shell-io-${s.id}").start()
    }

    private fun sendCommand(s: Session, cmd: String) {
        try {
            s.executor.execute {
                try {
                    val outWriter = synchronized(s.lock) { s.writer }
                    if (outWriter == null) {
                        runOnUiThread {
                            if (!s.closed) appendLog(s, "[Shell chưa sẵn sàng]\n")
                        }
                    } else {
                        runOnUiThread {
                            if (!s.closed) appendLog(s, "~ $ $cmd\n")
                        }
                        synchronized(s.lock) {
                            outWriter.write(cmd)
                            outWriter.newLine()
                            outWriter.flush()
                        }
                    }
                } catch (e: Exception) {
                    runOnUiThread {
                        if (!s.closed) appendLog(s, "[Send error: ${e.message}]\n")
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            // Phiên đã đóng.
        }
    }

    private fun sendInterrupt(s: Session) {
        try {
            s.executor.execute {
                try {
                    val outWriter = synchronized(s.lock) { s.writer }
                    if (outWriter != null) {
                        runOnUiThread {
                            if (!s.closed) appendLog(s, "^C\n")
                        }
                        synchronized(s.lock) {
                            outWriter.write("\u0003")
                            outWriter.flush()
                        }
                    }
                } catch (_: Exception) {
                }
            }
        } catch (_: RejectedExecutionException) {
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        sessions.forEach { destroySession(it) }
        sessions.clear()
    }

    companion object {
        private const val MAX_SESSIONS = 8
    }
}
