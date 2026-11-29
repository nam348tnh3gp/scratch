package com.tgfn.scratch

import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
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
    private var process: Process? = null
    private var writer: BufferedWriter? = null

    private val appPkg = "com.tgfn.scratch"
    private val hardPrefix = "/data/data/$appPkg/files/usr"
    private val hardRootfs = "/data/data/$appPkg/files/rootfs"
    private val hardHome = "/data/data/$appPkg/files/home"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val detectedAbi = resolveSupportedAbi()
        bootstrapRootfsAndSpm(detectedAbi)

        val logView = TextView(this).apply {
            text = "tgfn scratch shell ready\nABI=$detectedAbi\nPREFIX=$hardPrefix\nROOTFS=$hardRootfs\n"
            textSize = 12.5f
            typeface = Typeface.MONOSPACE
            setTextColor(0xFFE2E8F0.toInt())
            setPadding(20, 20, 20, 20)
        }

        val scrollView = ScrollView(this).apply {
            setBackgroundColor(0xFF0D1117.toInt())
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
            addView(logView)
        }

        val quickBar = HorizontalScrollView(this).apply {
            setBackgroundColor(0xFF161B22.toInt())
            setPadding(12, 8, 12, 8)
        }

        val quickRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }

        val quickCmds = listOf(
            "prefix" to "echo \$PREFIX && ls -la \$PREFIX/bin",
            "applets" to "busybox --list | head -n 20",
            "spm list" to "spm list",
            "uname" to "uname -a && getprop ro.product.cpu.abi 2>/dev/null || true"
        )

        quickCmds.forEach { (label, cmd) ->
            val btn = Button(this).apply {
                text = label
                textSize = 11f
                setOnClickListener { sendCommand(cmd, logView, scrollView) }
            }
            quickRow.addView(btn)
        }
        quickBar.addView(quickRow)

        val inputEdit = EditText(this).apply {
            hint = "Nhập lệnh shell (vd: busybox --list, spm list, ls \$PREFIX/bin)..."
            textSize = 13f
            typeface = Typeface.MONOSPACE
            layoutParams = LinearLayout.LayoutParams(
                0,
                LinearLayout.LayoutParams.WRAP_CONTENT,
                1f
            )
        }

        val runBtn = Button(this).apply {
            text = "Run"
        }

        val inputRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(12, 8, 12, 12)
            addView(inputEdit)
            addView(runBtn)
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xFF0D1117.toInt())
            setPadding(12, 48, 12, 12)
            addView(scrollView)
            addView(quickBar)
            addView(inputRow)
        }

        setContentView(root)
        startShell(logView, scrollView)

        runBtn.setOnClickListener {
            val cmd = inputEdit.text.toString()
            if (cmd.isNotBlank()) {
                sendCommand(cmd, logView, scrollView)
                inputEdit.text.clear()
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
        if (executable) {
            destFile.setExecutable(true, false)
        }
        return true
    }

    private fun createBusyboxApplets(binDir: File, busyboxFile: File) {
        if (!busyboxFile.exists() || !busyboxFile.canExecute()) return
        try {
            val proc = ProcessBuilder(busyboxFile.absolutePath, "--list").start()
            val applets = proc.inputStream.bufferedReader().readLines()
                .map { it.trim() }
                .filter { it.isNotEmpty() && it != "busybox" }
            proc.waitFor()
            for (applet in applets) {
                val linkFile = File(binDir, applet)
                if (!linkFile.exists()) {
                    try {
                        Runtime.getRuntime().exec(arrayOf("ln", "-sf", "busybox", linkFile.absolutePath)).waitFor()
                    } catch (_: Exception) {
                    }
                }
            }
        } catch (_: Exception) {
        }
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
  echo "${'$'}sum  ${'$'}CACHE/${'$'}file" | sha256sum -c - >/dev/null 2>&1 \
    || { rm -f "${'$'}CACHE/${'$'}file"; die "sai checksum: ${'$'}file"; }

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
        prefixSpm.setExecutable(true, false)
        extractAssetPath("$abi/spm", prefixSpm, executable = true)

        val prefixBusybox = File("$hardPrefix/bin/busybox")
        if (extractAssetPath("$abi/busybox", prefixBusybox, executable = true)) {
            val rootfsBusybox = File("$hardRootfs/bin/busybox")
            prefixBusybox.copyTo(rootfsBusybox, overwrite = true).setExecutable(true, false)
            createBusyboxApplets(File("$hardPrefix/bin"), prefixBusybox)
            createBusyboxApplets(File("$hardRootfs/bin"), rootfsBusybox)
        }

        extractAssetPath("$abi/spm-index", File("$hardPrefix/var/lib/spm/index"), executable = false)
        extractAssetPath("$abi/busybox-pkg.tar.gz", File("$hardPrefix/var/cache/spm/busybox-1.36.1-1.tar.gz"), executable = false)

        val rootfsSpm = File("$hardRootfs/usr/bin/spm")
        rootfsSpm.writeText(prefixSpm.readText())
        rootfsSpm.setExecutable(true, false)
    }

    private fun startShell(logView: TextView, scrollView: ScrollView) {
        executor.execute {
            try {
                val pb = ProcessBuilder("/system/bin/sh", "-")
                pb.redirectErrorStream(true)
                pb.directory(File(hardHome))

                val env = pb.environment()
                env["PREFIX"] = hardPrefix
                env["ROOTFS"] = hardRootfs
                env["HOME"] = hardHome
                env["TMPDIR"] = "$hardPrefix/tmp"
                env["PATH"] = "$hardPrefix/bin:$hardPrefix/sbin:/system/bin:/system/xbin"
                env["LD_LIBRARY_PATH"] = "$hardPrefix/lib"
                env["TERM"] = "xterm-256color"

                val proc = pb.start()
                process = proc
                val bw = BufferedWriter(OutputStreamWriter(proc.outputStream))
                writer = bw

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
            } catch (e: Exception) {
                runOnUiThread {
                    logView.append("Shell error: ${e.message}\n")
                }
            }
        }
    }

    private fun sendCommand(cmd: String, logView: TextView, scrollView: ScrollView) {
        executor.execute {
            try {
                runOnUiThread {
                    logView.append("$ $cmd\n")
                    scrollView.post { scrollView.fullScroll(ScrollView.FOCUS_DOWN) }
                }
                writer?.apply {
                    write(cmd)
                    newLine()
                    flush()
                }
            } catch (e: Exception) {
                runOnUiThread {
                    logView.append("Send error: ${e.message}\n")
                }
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            writer?.close()
            process?.destroy()
        } catch (_: Exception) {
        }
        executor.shutdownNow()
    }
}
