package com.tgfn.scratch

import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.File
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.util.concurrent.Executors

class MainActivity : AppCompatActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private val writerLock = Any()
    private var process: Process? = null
    private var writer: BufferedWriter? = null

    private val appPkg = "com.tgfn.scratch"
    private val hardPrefix = "/data/data/$appPkg/files/usr"
    private val hardRootfs = "/data/data/$appPkg/files/rootfs"
    private val hardHome = "/data/data/$appPkg/files/home"

    private val nativeLibDir: String
        get() = applicationInfo.nativeLibraryDir

    private val nativeBusyboxPath: String
        get() = "$nativeLibDir/libbusybox.so"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val detectedAbi = resolveSupportedAbi()
        bootstrapRootfsAndSpm(detectedAbi)

        val logView = TextView(this).apply {
            text = buildString {
                append("Welcome to tgfn scratch (Termux native runner)!\n\n")
                append("ABI        : $detectedAbi\n")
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

        val scrollView = ScrollView(this).apply {
            setBackgroundColor(0xFF000000.toInt())
            isFillViewport = true
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
            addView(logView)
        }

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
                    when (cmd) {
                        "__CLEAR__" -> {
                            logView.text = ""
                            scrollView.scrollTo(0, 0)
                        }
                        "__CTRL_C__" -> sendInterrupt(logView, scrollView)
                        else -> sendCommand(cmd, logView, scrollView)
                    }
                }
            }
            quickRow.addView(btn)
        }
        quickBar.addView(quickRow)

        val promptView = TextView(this).apply {
            text = "~ $ "
            textSize = 14f
            typeface = Typeface.MONOSPACE
            setTextColor(0xFF3FB950.toInt())
            gravity = Gravity.CENTER_VERTICAL
            setPadding(8, 0, 6, 0)
        }

        val inputEdit = EditText(this).apply {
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
            addView(scrollView)
            addView(quickBar)
            addView(inputRow)
        }

        setContentView(root)
        startShell(logView, scrollView)

        val submitAction = {
            val cmd = inputEdit.text.toString()
            if (cmd.isNotBlank()) {
                sendCommand(cmd, logView, scrollView)
                inputEdit.text.clear()
            }
        }

        runBtn.setOnClickListener { submitAction() }
        inputEdit.setOnEditorActionListener { _, actionId, _ ->
            if (actionId == EditorInfo.IME_ACTION_SEND || actionId == EditorInfo.IME_ACTION_DONE) {
                submitAction()
                true
            } else {
                false
            }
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

    private fun startShell(logView: TextView, scrollView: ScrollView) {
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
                process = proc
                val bw = BufferedWriter(OutputStreamWriter(proc.outputStream))
                synchronized(writerLock) {
                    writer = bw
                }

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

                BufferedReader(InputStreamReader(proc.inputStream)).use { reader ->
                    var line: String?
                    while (reader.readLine().also { line = it } != null) {
                        val out = line ?: continue
                        runOnUiThread {
                            logView.append("$out\n")
                            scrollView.post { scrollView.fullScroll(ScrollView.FOCUS_DOWN) }
                        }
                    }
                }

                val exitCode = proc.waitFor()
                runOnUiThread {
                    logView.append("\n[Process exited with code $exitCode]\n")
                    scrollView.post { scrollView.fullScroll(ScrollView.FOCUS_DOWN) }
                }
            } catch (e: Exception) {
                runOnUiThread {
                    logView.append("\n[Shell error: ${e.message}]\n")
                }
            }
        }, "scratch-shell-io").start()
    }

    private fun sendCommand(cmd: String, logView: TextView, scrollView: ScrollView) {
        executor.execute {
            try {
                val outWriter = synchronized(writerLock) { writer }
                if (outWriter == null) {
                    runOnUiThread {
                        logView.append("[Shell chưa sẵn sàng]\n")
                    }
                    return@execute
                }
                runOnUiThread {
                    logView.append("~ $ $cmd\n")
                    scrollView.post { scrollView.fullScroll(ScrollView.FOCUS_DOWN) }
                }
                synchronized(writerLock) {
                    outWriter.write(cmd)
                    outWriter.newLine()
                    outWriter.flush()
                }
            } catch (e: Exception) {
                runOnUiThread {
                    logView.append("[Send error: ${e.message}]\n")
                }
            }
        }
    }

    private fun sendInterrupt(logView: TextView, scrollView: ScrollView) {
        executor.execute {
            try {
                val outWriter = synchronized(writerLock) { writer } ?: return@execute
                runOnUiThread {
                    logView.append("^C\n")
                    scrollView.post { scrollView.fullScroll(ScrollView.FOCUS_DOWN) }
                }
                synchronized(writerLock) {
                    outWriter.write("\u0003")
                    outWriter.flush()
                }
            } catch (_: Exception) {
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            synchronized(writerLock) {
                writer?.close()
                writer = null
            }
            process?.destroy()
        } catch (_: Exception) {
        }
        executor.shutdownNow()
    }
}
