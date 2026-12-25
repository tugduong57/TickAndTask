package com.tugduong57.tick_and_task

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tick_and_task/app")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // SHA-1 of the key this APK is signed with, to compare
                    // with the Android OAuth client in Google Cloud.
                    "signingSha1" -> result.success(signingSha1())
                    // "Tải xuống" on a Task's image: a copy in the gallery.
                    "saveImage" -> saveImage(
                        call.argument<String>("path"),
                        call.argument<String>("name"),
                        result,
                    )
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun signingSha1(): String? = try {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.GET_SIGNING_CERTIFICATES,
            ).signingInfo?.apkContentsSigners
        } else {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
                .signatures
        }
        signatures?.firstOrNull()?.let { sig ->
            MessageDigest.getInstance("SHA-1").digest(sig.toByteArray())
                .joinToString(":") { "%02X".format(it) }
        }
    } catch (e: Exception) {
        null
    }

    /**
     * Copies the JPEG at [path] to Pictures/Tick and Task, where the
     * gallery shows it. Answers with where it went, or a "permission"
     * error on Android 9 and older until storage access is allowed.
     */
    private fun saveImage(path: String?, name: String?, result: MethodChannel.Result) {
        val source = path?.let(::File)
        if (source == null || !source.exists() || name.isNullOrBlank()) {
            result.error("missing", "Không tìm thấy ảnh", null)
            return
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, name)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(
                        MediaStore.Images.Media.RELATIVE_PATH,
                        "${Environment.DIRECTORY_PICTURES}/$IMAGE_FOLDER",
                    )
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val resolver = contentResolver
                val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: throw IllegalStateException("MediaStore insert failed")
                try {
                    resolver.openOutputStream(uri)!!.use { out ->
                        source.inputStream().use { it.copyTo(out) }
                    }
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                } catch (e: Exception) {
                    resolver.delete(uri, null, null)
                    throw e
                }
                result.success(uri.toString())
            } else {
                if (checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
                    PackageManager.PERMISSION_GRANTED
                ) {
                    requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 57)
                    result.error("permission", "Storage permission needed", null)
                    return
                }
                @Suppress("DEPRECATION")
                val dir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                    IMAGE_FOLDER,
                )
                dir.mkdirs()
                val target = File(dir, name)
                source.copyTo(target, overwrite = true)
                MediaScannerConnection.scanFile(this, arrayOf(target.path), arrayOf("image/jpeg"), null)
                result.success(target.path)
            }
        } catch (e: Exception) {
            result.error("failed", e.message, null)
        }
    }

    companion object {
        /** androidImageFolder in lib/services/image_download.dart. */
        const val IMAGE_FOLDER = "Tick and Task"
    }
}
