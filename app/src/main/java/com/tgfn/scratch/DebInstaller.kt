package com.tgfn.scratch

import android.system.Os
import java.io.ByteArrayInputStream
import java.io.DataInputStream
import java.io.EOFException
import java.io.File
import java.io.InputStream
import java.util.zip.GZIPInputStream

/**
 * Cài một gói .deb (kiểu Termux: ar gồm debian-binary, control.tar.*, data.tar.gz) vào [prefix] mà không cần
 * dpkg/busybox: đọc ar, giải gzip, đọc tar (ustar, GNU longname, PAX path/linkpath).
 * Chỉ nhận data.tar.gz hoặc data.tar (spm trên máy cũng ưu tiên gzip vì busybox của app không có xz).
 *
 * Đường dẫn trong gói là `data/data/<app>/files/usr/...`; phần nằm ngoài prefix bị bỏ qua, `..` bị từ chối.
 */
class DebInstaller(
    private val prefix: File,
    private val appPrefixInDeb: String,
    private val symlink: (target: String, link: String) -> Unit = { t, l -> Os.symlink(t, l) },
) {
    /**
     * Trả về danh sách file/symlink đã cài, tính từ prefix (ví dụ "bin/bash").
     * [onProgress] nhận phần trăm 0..100 của gói này (gọi khi số phần trăm đổi, từ luồng đang gọi [install]).
     */
    fun install(deb: InputStream, onProgress: ((percent: Int) -> Unit)? = null): List<String> {
        onProgress?.invoke(0)
        val data = readDataMember(DataInputStream(deb.buffered()))
        val files = extractTar(data, onProgress)
        onProgress?.invoke(100)
        return files
    }

    private fun readDataMember(input: DataInputStream): ByteArray {
        val magic = ByteArray(8)
        input.readFully(magic)
        require(String(magic, Charsets.ISO_8859_1) == "!<arch>\n") { "không phải file .deb (thiếu !<arch>)" }
        while (true) {
            val hdr = ByteArray(60)
            try { input.readFully(hdr) } catch (_: EOFException) { break }
            val name = String(hdr, 0, 16, Charsets.ISO_8859_1).trim().trimEnd('/')
            val size = String(hdr, 48, 10, Charsets.ISO_8859_1).trim().toLong()
            require(size in 0..(512L * 1024 * 1024)) { "kích thước member không hợp lệ: $size" }
            if (name.startsWith("data.tar")) {
                val payload = ByteArray(size.toInt())
                input.readFully(payload)
                return when {
                    name == "data.tar.gz" ->
                        GZIPInputStream(ByteArrayInputStream(payload)).use { it.readBytes() }
                    name == "data.tar" -> payload
                    else -> throw IllegalArgumentException("chưa hỗ trợ $name (hãy đóng gói bằng gzip)")
                }
            }
            var skip = size + (size % 2)
            while (skip > 0) {
                val n = input.skip(skip)
                if (n <= 0) throw EOFException("cắt cụt trong ar")
                skip -= n
            }
        }
        throw IllegalArgumentException("không có data.tar.* trong .deb")
    }

    private fun cstr(b: ByteArray, off: Int, len: Int): String {
        var end = off
        while (end < off + len && b[end] != 0.toByte()) end++
        return String(b, off, end - off, Charsets.UTF_8)
    }

    private fun octal(b: ByteArray, off: Int, len: Int): Long {
        if (b[off].toInt() and 0x80 != 0) {       // base-256 (file > 8 GiB), hiếm
            var v = (b[off].toInt() and 0x7f).toLong()
            for (i in 1 until len) v = (v shl 8) or (b[off + i].toLong() and 0xff)
            return v
        }
        val s = cstr(b, off, len).trim()
        return if (s.isEmpty()) 0 else s.toLong(8)
    }

    private fun relative(rawName: String): String? {
        var n = rawName.removePrefix("./").trimStart('/')
        val app = appPrefixInDeb.trimStart('/')
        n = when {
            n == app || n == "$app/" -> ""
            n.startsWith("$app/") -> n.removePrefix("$app/")
            else -> return null                      // ngoài prefix (vd. data/ , data/data/...)
        }
        n = n.trimEnd('/')
        if (n.split('/').any { it == ".." }) throw SecurityException("đường dẫn có '..': $rawName")
        return n
    }

    private fun extractTar(tar: ByteArray, onProgress: ((percent: Int) -> Unit)? = null): List<String> {
        val installed = ArrayList<String>()
        var pos = 0
        var lastPercent = -1
        var longName: String? = null
        var longLink: String? = null
        var paxPath: String? = null
        var paxLink: String? = null
        val canonicalPrefix = prefix.canonicalFile
        while (pos + 512 <= tar.size) {
            if (onProgress != null && tar.isNotEmpty()) {
                val percent = (pos.toLong() * 100 / tar.size).toInt().coerceIn(0, 99)
                if (percent != lastPercent) { lastPercent = percent; onProgress(percent) }
            }
            if (tar.copyOfRange(pos, pos + 512).all { it == 0.toByte() }) break
            val hdr = tar.copyOfRange(pos, pos + 512)
            val size = octal(hdr, 124, 12)
            val type = hdr[156].toInt().toChar()
            val mode = octal(hdr, 100, 8).toInt()
            val bodyStart = pos + 512
            val bodyLen = size.toInt()
            pos = bodyStart + ((bodyLen + 511) / 512) * 512

            when (type) {
                'L' -> { longName = cstr(tar, bodyStart, bodyLen); continue }
                'K' -> { longLink = cstr(tar, bodyStart, bodyLen); continue }
                'x' -> {                                 // PAX: "len key=value\n"
                    val text = String(tar, bodyStart, bodyLen, Charsets.UTF_8)
                    for (line in text.split('\n')) {
                        val kv = line.substringAfter(' ', "")
                        when {
                            kv.startsWith("path=") -> paxPath = kv.removePrefix("path=")
                            kv.startsWith("linkpath=") -> paxLink = kv.removePrefix("linkpath=")
                        }
                    }
                    continue
                }
                'g' -> continue
            }

            var name = longName ?: paxPath ?: run {
                val base = cstr(hdr, 0, 100)
                val pfx = if (cstr(hdr, 257, 6).startsWith("ustar")) cstr(hdr, 345, 155) else ""
                if (pfx.isEmpty()) base else "$pfx/$base"
            }
            val link = longLink ?: paxLink ?: cstr(hdr, 157, 100)
            longName = null; longLink = null; paxPath = null; paxLink = null

            val rel = relative(name) ?: continue
            if (rel.isEmpty()) continue
            val dest = File(prefix, rel)
            // chống thoát khỏi prefix qua symlink có sẵn
            val parent = dest.parentFile ?: continue
            parent.mkdirs()
            if (!parent.canonicalFile.path.startsWith(canonicalPrefix.path)) {
                throw SecurityException("thoát khỏi prefix: $name")
            }

            when (type) {
                '5' -> { dest.mkdirs(); dest.setExecutable(true, false); dest.setReadable(true, false) }
                '2' -> {
                    deleteIfExists(dest)
                    symlink(link, dest.path)
                    installed.add(rel)
                }
                '1' -> {                                 // hard link: sao chép từ file đã giải nén
                    val src = relative(link)?.let { File(prefix, it) }
                    if (src != null && src.isFile) {
                        deleteIfExists(dest)
                        src.copyTo(dest, overwrite = true)
                        applyMode(dest, mode)
                        installed.add(rel)
                    }
                }
                '0', '\u0000', '7' -> {
                    deleteIfExists(dest)
                    dest.outputStream().use { it.write(tar, bodyStart, bodyLen) }
                    applyMode(dest, mode)
                    installed.add(rel)
                }
                else -> { /* thiết bị, fifo... bỏ qua */ }
            }
        }
        return installed
    }

    private fun deleteIfExists(f: File) {
        // File.exists() theo symlink; kiểm tra bằng canonical/isSymlink không có ở API 24 nên xoá thẳng.
        f.delete()
    }

    private fun applyMode(f: File, mode: Int) {
        f.setReadable(true, false)
        f.setWritable(true, true)
        if (mode and 0b001_001_001 != 0) f.setExecutable(true, false)
    }
}
