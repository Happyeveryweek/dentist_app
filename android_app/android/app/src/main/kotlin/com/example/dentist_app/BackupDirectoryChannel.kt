package com.example.dentist_app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors

/** 只在用户授权目录的 dentist_app_backups 子目录管理本应用的备份。 */
class BackupDirectoryChannel(private val activity: Activity, messenger: BinaryMessenger) {
    companion object {
        private const val CHANNEL = "dentist_app/backup_directory"
        private const val REQUEST_DIRECTORY = 43230
        private const val BACKUP_FOLDER = "dentist_app_backups"
        private const val MAX_METADATA_BYTES = 65536
        private const val GRANTS = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }

    private val resolver = activity.contentResolver
    private val worker = Executors.newSingleThreadExecutor()
    private val channel = MethodChannel(messenger, CHANNEL)
    private var pickerResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "choose") {
                if (pickerResult != null) {
                    result.error("busy", "文件夹选择器已打开", null)
                } else {
                    pickerResult = result
                    try {
                        activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(GRANTS or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
                        }, REQUEST_DIRECTORY)
                    } catch (_: Exception) {
                        pickerResult = null
                        result.error("unavailable", "无法打开系统文件夹选择器", null)
                    }
                }
            } else if (call.method in setOf("check", "upload", "list", "download", "delete")) {
                execute(result) { handle(call) }
            } else {
                result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_DIRECTORY) return false
        val result = pickerResult ?: return true
        pickerResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        val granted = data.flags and GRANTS
        execute(result) {
            if (granted != GRANTS) throw SecurityException()
            resolver.takePersistableUriPermission(uri, granted)
            val root = root(uri.toString())
            // 实际探测写入权限；失败时不让 Dart 保存这个位置。
            val probe = DocumentsContract.createDocument(resolver, root, "application/octet-stream", ".dentist_probe_${UUID.randomUUID()}")
                ?: throw IOException()
            try {
                resolver.openOutputStream(probe, "w")?.use { it.write(0) } ?: throw IOException()
            } finally {
                if (!DocumentsContract.deleteDocument(resolver, probe)) throw IOException()
            }
            mapOf("uri" to uri.toString(), "label" to displayName(root))
        }
        return true
    }

    private fun execute(result: MethodChannel.Result, action: () -> Any?) {
        worker.execute {
            try {
                val value = action()
                activity.runOnUiThread { result.success(value) }
            } catch (_: SecurityException) {
                activity.runOnUiThread { result.error("permission_lost", "备份文件夹授权已失效，请重新选择文件夹", null) }
            } catch (_: Exception) {
                activity.runOnUiThread { result.error("storage_error", "无法读写备份文件夹，请检查目录、存储空间及授权", null) }
            }
        }
    }

    private fun handle(call: MethodCall): Any? {
        val tree = argument(call, "tree")
        val root = root(tree)
        if (call.method == "check") return displayName(root)
        val target = argument(call, "target")
        require(target == "replica" || target == "standalone")
        val folder = folder(root, target, call.method == "upload")
        if (folder == null) {
            if (call.method == "list") return emptyList<Any>()
            throw IOException()
        }
        if (call.method == "list") {
            val entries = children(folder)
            val locations = listOf(folder to false) + entries.filter {
                it.directory && validName("${it.name}.sqlite", target)
            }.map { it.uri to true }
            return locations.flatMap { (location, grouped) ->
                val documents = children(location).associateBy { it.name }
                documents.values.filter { !it.directory && it.name.endsWith(".sqlite.meta.json") }.mapNotNull { meta ->
                    val name = meta.name.removeSuffix(".meta.json")
                    if (!validName(name, target)) return@mapNotNull null
                    if (grouped && displayName(location) != name.removeSuffix(".sqlite")) return@mapNotNull null
                    val file = documents[name]
                    // 单条损坏不阻断其他备份的读取。
                    val metadata = runCatching { readMetadata(meta.uri) }.getOrNull() ?: return@mapNotNull null
                    mapOf("name" to name, "uri" to file?.uri?.toString(), "size" to file?.size,
                        "metadata" to metadata, "manifest" to documents.containsKey("$name.manifest.json"),
                        "grouped" to grouped)
                }
            }
        }
        val name = argument(call, "name")
        require(validName(name, target))
        val grouped = call.argument<Boolean>("grouped") == true
        val groupName = name.removeSuffix(".sqlite")
        val names = listOf(name, "$name.manifest.json", "$name.meta.json")
        val entries = children(folder)
        return when (call.method) {
            "upload" -> {
                val local = privateCacheDirectory(argument(call, "directory"))
                val required = if (target == "replica") names else listOf(name, "$name.meta.json")
                if (required.any { !File(local, it).isFile }) throw IOException()
                if (entries.any { it.name in names || it.name == groupName }) throw IOException()
                var createdFolder: Uri? = null
                val created = mutableListOf<Uri>()
                try {
                    val destination = if (grouped) {
                        DocumentsContract.createDocument(resolver, folder, DocumentsContract.Document.MIME_TYPE_DIR, groupName)
                            ?.also { createdFolder = it } ?: throw IOException()
                    } else folder
                    if (grouped && displayName(destination) != groupName) throw IOException()
                    var fileUri: Uri? = null
                    for (filename in required) {
                        val uri = DocumentsContract.createDocument(resolver, destination, "application/octet-stream", filename)
                            ?: throw IOException()
                        created.add(uri)
                        if (displayName(uri, directoryRequired = false) != filename) throw IOException()
                        val source = File(local, filename)
                        source.inputStream().use { input ->
                            resolver.openOutputStream(uri, "w")?.use { output -> input.copyTo(output) } ?: throw IOException()
                        }
                        val expected = source.inputStream().use { digest(it) }
                        val actual = resolver.openInputStream(uri)?.use { digest(it) } ?: throw IOException()
                        if (expected != actual) throw IOException()
                        if (filename == name) fileUri = uri
                    }
                    fileUri?.toString() ?: throw IOException()
                } catch (error: Exception) {
                    created.asReversed().forEach { uri -> runCatching { DocumentsContract.deleteDocument(resolver, uri) } }
                    createdFolder?.let { uri -> runCatching {
                        if (children(uri).isEmpty()) DocumentsContract.deleteDocument(resolver, uri)
                    } }
                    throw error
                }
            }
            "download", "delete" -> {
                val location = if (grouped) {
                    entries.singleOrNull { it.name == groupName && it.directory }?.uri ?: throw IOException()
                } else folder
                val documents = children(location).associateBy { it.name }
                if (call.method == "download") {
                    val local = privateCacheDirectory(argument(call, "directory"))
                    val required = if (target == "replica") names else listOf(name, "$name.meta.json")
                    for (filename in required) {
                        val document = documents[filename]?.takeIf { !it.directory } ?: throw IOException()
                        val output = File(local, filename)
                        if (output.exists()) throw IOException()
                        resolver.openInputStream(document.uri)?.use { input -> output.outputStream().use { input.copyTo(it) } }
                            ?: throw IOException()
                    }
                } else {
                    // 元数据最后删除；仅清理这一份备份的文件及空目录。
                    for (filename in names) {
                        documents[filename]?.let {
                            if (it.directory || !DocumentsContract.deleteDocument(resolver, it.uri)) throw IOException()
                        }
                    }
                    if (grouped && children(location).isEmpty()) {
                        if (!DocumentsContract.deleteDocument(resolver, location)) throw IOException()
                    }
                }
                null
            }
            else -> throw IllegalArgumentException()
        }
    }
    private fun argument(call: MethodCall, name: String): String =
        call.argument<String>(name)?.takeIf { it.isNotBlank() } ?: throw IllegalArgumentException()

    private fun validName(name: String, target: String): Boolean =
        Regex("${target}_\\d{8}_\\d{6}(?:_\\d{2,})?\\.sqlite").matches(name)

    private fun privateCacheDirectory(path: String): File {
        val directory = File(path).canonicalFile
        require(directory.path.startsWith(activity.cacheDir.canonicalPath + File.separator))
        require(directory.isDirectory)
        return directory
    }

    private fun root(value: String): Uri {
        val tree = Uri.parse(value)
        if (tree.scheme != "content" || !DocumentsContract.isTreeUri(tree)) throw SecurityException()
        if (resolver.persistedUriPermissions.none { it.uri == tree && it.isReadPermission && it.isWritePermission }) {
            throw SecurityException()
        }
        val root = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        displayName(root) // 同时检查目录是否仍然存在。
        return root
    }

    private data class Document(val name: String, val uri: Uri, val size: Long, val directory: Boolean)

    private fun children(parent: Uri): List<Document> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(parent, DocumentsContract.getDocumentId(parent))
        val columns = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_SIZE, DocumentsContract.Document.COLUMN_MIME_TYPE)
        return resolver.query(uri, columns, null, null, null)?.use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(Document(cursor.getString(1), DocumentsContract.buildDocumentUriUsingTree(parent, cursor.getString(0)),
                        cursor.getLong(2), cursor.getString(3) == DocumentsContract.Document.MIME_TYPE_DIR))
                }
            }
        } ?: throw IOException()
    }

    private fun folder(root: Uri, target: String, create: Boolean): Uri? {
        var current = root
        for (name in listOf(BACKUP_FOLDER, target)) {
            val existing = children(current).firstOrNull { it.name == name }
            if (existing != null) {
                if (!existing.directory) throw IOException()
                current = existing.uri
            } else if (create) {
                current = DocumentsContract.createDocument(resolver, current, DocumentsContract.Document.MIME_TYPE_DIR, name)
                    ?: throw IOException()
            } else return null
        }
        return current
    }

    private fun displayName(uri: Uri, directoryRequired: Boolean = true): String {
        val columns = arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
        return resolver.query(uri, columns, null, null, null)?.use {
            if (!it.moveToFirst()) throw IOException()
            checkedBackupDocumentName(it.getString(0), it.getString(1), directoryRequired)
        } ?: throw IOException()
    }

    private fun readMetadata(uri: Uri): String? = resolver.openInputStream(uri)?.use {
        val buffer = ByteArray(MAX_METADATA_BYTES + 1)
        var length = 0
        while (length < buffer.size) {
            val count = it.read(buffer, length, buffer.size - length)
            if (count < 0) break
            length += count
        }
        if (length > MAX_METADATA_BYTES) null else String(buffer, 0, length, Charsets.UTF_8)
    }

    private fun digest(input: java.io.InputStream): String {
        val hash = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(65536)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            hash.update(buffer, 0, count)
        }
        return hash.digest().joinToString("") { "%02x".format(it) }
    }
}

internal fun checkedBackupDocumentName(
    name: String?,
    mimeType: String?,
    directoryRequired: Boolean
): String {
    if (name.isNullOrEmpty() ||
        (directoryRequired && mimeType != DocumentsContract.Document.MIME_TYPE_DIR)) {
        throw IOException()
    }
    return name
}
