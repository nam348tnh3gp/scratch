package com.tgfn.scratch

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.system.Os
import android.system.OsConstants
import android.widget.Toast
import java.io.File

/**
 * Giống termux-setup-storage: xin quyền bộ nhớ rồi tạo ~/storage với các liên kết tới bộ nhớ chung
 * (shared, downloads, dcim, pictures, music, movies) và thư mục riêng của app trên từng thẻ nhớ (external-N).
 * Lệnh `scratch-setup-storage` mở activity này bằng `am start`; file ~/storage/.ok báo cho lệnh biết đã xong.
 */
class StorageSetupActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 23 && !hasPermission()) {
            requestPermissions(
                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.WRITE_EXTERNAL_STORAGE),
                REQUEST_STORAGE
            )
            return
        }
        setupAndFinish()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_STORAGE && hasPermission()) {
            setupAndFinish()
        } else {
            Toast.makeText(this, "Chưa được cấp quyền Bộ nhớ", Toast.LENGTH_LONG).show()
            finish()
        }
    }

    private fun hasPermission(): Boolean =
        checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    private fun setupAndFinish() {
        try {
            createLinks()
            Toast.makeText(this, "Đã tạo ~/storage", Toast.LENGTH_SHORT).show()
        } catch (e: Exception) {
            Toast.makeText(this, "Lỗi tạo ~/storage: ${e.message}", Toast.LENGTH_LONG).show()
        }
        finish()
    }

    private fun createLinks() {
        val dir = File(File(filesDir, "home"), "storage")
        dir.mkdirs()
        // xoá các liên kết cũ (kể cả liên kết hỏng) rồi tạo lại
        dir.listFiles()?.forEach { f ->
            try {
                if (OsConstants.S_ISLNK(Os.lstat(f.path).st_mode)) f.delete()
            } catch (_: Exception) {
            }
        }
        link(dir, "shared", Environment.getExternalStorageDirectory())
        link(dir, "downloads", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS))
        link(dir, "dcim", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DCIM))
        link(dir, "pictures", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES))
        link(dir, "music", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC))
        link(dir, "movies", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES))
        // thư mục riêng của app trên từng bộ nhớ ngoài (thẻ nhớ ghi được không cần quyền đặc biệt): external-1, external-2...
        getExternalFilesDirs(null).forEachIndexed { i, d ->
            if (d != null) {
                d.mkdirs()
                link(dir, "external-${i + 1}", d)
            }
        }
        File(dir, ".ok").writeText("ok\n")
    }

    private fun link(dir: File, name: String, target: File) {
        try {
            target.mkdirs()
            Os.symlink(target.absolutePath, File(dir, name).path)
        } catch (_: Exception) {
        }
    }

    private companion object {
        const val REQUEST_STORAGE = 1001
    }
}
