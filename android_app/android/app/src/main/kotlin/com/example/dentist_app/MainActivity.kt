package com.example.dentist_app

import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private var backupDirectory: BackupDirectoryChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        backupDirectory = BackupDirectoryChannel(this, flutterEngine.dartExecutor.binaryMessenger)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dentist_app/gallery_saver",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveImage" -> {
                    val fileName = call.argument<String>("fileName")
                        ?: "patient_${System.currentTimeMillis()}.jpg"
                    val filePath = call.argument<String>("filePath")
                    val bytes = call.argument<ByteArray>("bytes")
                    try {
                        val uri = when {
                            !filePath.isNullOrBlank() -> {
                                val file = File(filePath)
                                if (!file.isFile || file.length() <= 0L) {
                                    result.error("invalid_args", "filePath 无效", null)
                                    return@setMethodCallHandler
                                }
                                saveFileToGallery(file, fileName)
                            }
                            bytes != null && bytes.isNotEmpty() -> saveImageToGallery(bytes, fileName)
                            else -> {
                                result.error("invalid_args", "需要 filePath 或 bytes", null)
                                return@setMethodCallHandler
                            }
                        }
                        if (uri != null) {
                            result.success(uri.toString())
                        } else {
                            result.error("save_failed", "MediaStore insert returned null", null)
                        }
                    } catch (e: Exception) {
                        result.error("save_failed", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun saveFileToGallery(file: File, fileName: String): android.net.Uri? {
        val resolver = applicationContext.contentResolver
        val mime = mimeFor(fileName)
        val values = contentValues(fileName, mime)
        val collection = collectionUri()
        val uri = resolver.insert(collection, values) ?: return null
        try {
            resolver.openOutputStream(uri)?.use { output ->
                file.inputStream().use { input -> input.copyTo(output) }
            } ?: throw IOException("无法打开输出流")
            clearPending(uri, values)
            return uri
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    private fun saveImageToGallery(bytes: ByteArray, fileName: String): android.net.Uri? {
        val resolver = applicationContext.contentResolver
        val mime = mimeFor(fileName)
        val values = contentValues(fileName, mime)
        val collection = collectionUri()
        val uri = resolver.insert(collection, values) ?: return null
        try {
            resolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IOException("无法打开输出流")
            clearPending(uri, values)
            return uri
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    private fun mimeFor(fileName: String): String = when {
        fileName.endsWith(".png", ignoreCase = true) -> "image/png"
        fileName.endsWith(".webp", ignoreCase = true) -> "image/webp"
        else -> "image/jpeg"
    }

    private fun contentValues(fileName: String, mime: String): ContentValues =
        ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    Environment.DIRECTORY_PICTURES + "/DentistApp",
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
        }

    private fun collectionUri(): android.net.Uri =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }

    private fun clearPending(uri: android.net.Uri, values: ContentValues) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            applicationContext.contentResolver.update(uri, values, null, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (backupDirectory?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        backupDirectory?.dispose()
        backupDirectory = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
