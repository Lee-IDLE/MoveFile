package com.folderdownload.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.StatFs
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.Settings
import android.system.Os
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.random.Random

/**
 * SAF bridge (§9.3, §17.5). All methods run on an IO executor and report
 * PlatformException codes that match FdErrorCode names.
 */
class SafPlugin(private val activity: Activity) : MethodChannel.MethodCallHandler {

    private val io = Executors.newSingleThreadExecutor()
    private val handles = HashMap<Int, OutputStream>()
    private val readHandles = HashMap<Int, InputStream>()
    private var nextHandle = 1
    private var nextReadHandle = 1
    private var pendingPick: MethodChannel.Result? = null
    private var pendingSourcePick: MethodChannel.Result? = null
    private var pendingFilePick: MethodChannel.Result? = null

    private val pickLauncher = (activity as ComponentActivity).registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        val pending = pendingPick
        pendingPick = null
        if (pending == null) return@registerForActivityResult
        if (result.resultCode != Activity.RESULT_OK) {
            pending.success(null)
            return@registerForActivityResult
        }
        val uri = result.data?.data
        if (uri == null) {
            pending.success(null)
            return@registerForActivityResult
        }
        try {
            activity.contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
            pending.success(mapOf("uri" to uri.toString(), "label" to treeLabel(uri)))
        } catch (e: SecurityException) {
            pending.error("DEST_NO_PERMISSION", e.message, null)
        }
    }

    /** §17.5: send-side folder pick, no persistable grant. */
    private val sourceTreeLauncher = (activity as ComponentActivity).registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        val pending = pendingSourcePick
        pendingSourcePick = null
        if (pending == null) return@registerForActivityResult
        val uri = if (result.resultCode == Activity.RESULT_OK) result.data?.data else null
        if (uri == null) {
            pending.success(null)
            return@registerForActivityResult
        }
        pending.success(mapOf("uri" to uri.toString(), "label" to treeLabel(uri)))
    }

    /** §17.5: send-side document pick, one or many. */
    private val filePickLauncher = (activity as ComponentActivity).registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        val pending = pendingFilePick
        pendingFilePick = null
        if (pending == null) return@registerForActivityResult
        if (result.resultCode != Activity.RESULT_OK) {
            pending.success(null)
            return@registerForActivityResult
        }
        val uris = mutableListOf<Uri>()
        val clip = result.data?.clipData
        if (clip != null) {
            for (index in 0 until clip.itemCount) uris.add(clip.getItemAt(index).uri)
        } else {
            result.data?.data?.let { uris.add(it) }
        }
        if (uris.isEmpty()) {
            pending.success(null)
            return@registerForActivityResult
        }
        pending.success(uris.mapNotNull { docInfo(it) })
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickTree" -> pickTree(result)
            "pickSourceTree" -> pickSourceTree(result)
            "pickFiles" -> pickFiles(result)
            "openAppSettings" -> openAppSettings(result)
            "hasPermission" -> runIo(result) { hasPermission(call.arguments as String) }
            "childDocs" -> runIo(result) { childDocs(call.arguments as String) }
            "queryDoc" -> runReadIo(result) { queryDoc(call.arguments as String) }
            "createDir" -> runIo(result) {
                val args = call.arguments as Map<*, *>
                createDir(args["parent"] as String, args["name"] as String)
            }
            "createFile" -> runIo(result) {
                val args = call.arguments as Map<*, *>
                createFile(args["parent"] as String, args["name"] as String)
            }
            "openWrite" -> runIo(result) { openWrite(call.arguments as String) }
            "write" -> runIo(result) {
                val args = call.arguments as Map<*, *>
                write((args["handle"] as Number).toInt(), args["bytes"] as ByteArray)
                null
            }
            "closeWrite" -> runIo(result) {
                closeWrite((call.arguments as Number).toInt())
                null
            }
            "sha256" -> runIo(result) { sha256(call.arguments as String) }
            "rename" -> runIo(result) {
                val args = call.arguments as Map<*, *>
                rename(args["uri"] as String, args["name"] as String)
            }
            "delete" -> runIo(result) {
                delete(call.arguments as String)
                null
            }
            "freeBytes" -> runIo(result) { freeBytes(call.arguments as String) }
            "openRead" -> runReadIo(result) { openRead(call.arguments as String) }
            "read" -> runReadIo(result) {
                val args = call.arguments as Map<*, *>
                read((args["handle"] as Number).toInt(), (args["max"] as Number).toInt())
            }
            "closeRead" -> runReadIo(result) {
                closeRead((call.arguments as Number).toInt())
                null
            }
            else -> result.notImplemented()
        }
    }

    private fun runIo(result: MethodChannel.Result, block: () -> Any?) {
        io.execute {
            try {
                val value = block()
                activity.runOnUiThread { result.success(value) }
            } catch (e: SecurityException) {
                activity.runOnUiThread { result.error("DEST_NO_PERMISSION", e.message, null) }
            } catch (e: IOException) {
                val code = if (isNoSpace(e)) "DEST_NO_SPACE" else "FILE_WRITE_FAILED"
                activity.runOnUiThread { result.error(code, e.message, null) }
            } catch (e: Exception) {
                activity.runOnUiThread { result.error("FILE_WRITE_FAILED", e.message, null) }
            }
        }
    }

    /** §17.5: read-side calls never report DEST_* (§17.11-3). */
    private fun runReadIo(result: MethodChannel.Result, block: () -> Any?) {
        io.execute {
            try {
                val value = block()
                activity.runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                // §11: the class name is what the Dart side logs on failure.
                activity.runOnUiThread {
                    result.error("FILE_READ_FAILED", "${e.javaClass.simpleName}: ${e.message}", null)
                }
            }
        }
    }

    private fun pickTree(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("FILE_WRITE_FAILED", "picker already open", null)
            return
        }
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            )
        }
        try {
            pickLauncher.launch(intent)
        } catch (e: Exception) {
            pendingPick = null
            result.error("FILE_WRITE_FAILED", e.message, null)
        }
    }

    private fun pickSourceTree(result: MethodChannel.Result) {
        if (pendingSourcePick != null) {
            result.error("FILE_READ_FAILED", "picker already open", null)
            return
        }
        pendingSourcePick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            )
        }
        try {
            sourceTreeLauncher.launch(intent)
        } catch (e: Exception) {
            pendingSourcePick = null
            result.error("FILE_READ_FAILED", e.message, null)
        }
    }

    private fun pickFiles(result: MethodChannel.Result) {
        if (pendingFilePick != null) {
            result.error("FILE_READ_FAILED", "picker already open", null)
            return
        }
        pendingFilePick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            filePickLauncher.launch(intent)
        } catch (e: Exception) {
            pendingFilePick = null
            result.error("FILE_READ_FAILED", e.message, null)
        }
    }

    private fun queryDoc(docUri: String): Map<String, Any?>? = docInfo(Uri.parse(docUri))

    private fun docInfo(uri: Uri): Map<String, Any?>? {
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_FLAGS
        )
        activity.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
            if (!cursor.moveToFirst()) return null
            val name = cursor.getString(0) ?: return null
            val size = if (cursor.isNull(1)) -1L else cursor.getLong(1)
            val flags = if (cursor.isNull(2)) 0 else cursor.getInt(2)
            val virtual = (flags and DocumentsContract.Document.FLAG_VIRTUAL_DOCUMENT) != 0
            return mapOf(
                "uri" to uri.toString(),
                "name" to name,
                "size" to size,
                "virtual" to virtual
            )
        }
        return null
    }

    private fun openRead(docUri: String): Int {
        val stream = activity.contentResolver.openInputStream(Uri.parse(docUri))
            ?: throw IOException("openInputStream returned null")
        val handle = nextReadHandle++
        readHandles[handle] = stream
        return handle
    }

    private fun read(handle: Int, max: Int): ByteArray {
        val stream = readHandles[handle] ?: throw IOException("unknown handle $handle")
        val buffer = ByteArray(max.coerceAtLeast(1))
        val count = stream.read(buffer)
        return if (count <= 0) ByteArray(0) else buffer.copyOf(count)
    }

    private fun closeRead(handle: Int) {
        val stream = readHandles.remove(handle) ?: return
        try {
            stream.close()
        } catch (_: Exception) {
        }
    }

    private fun openAppSettings(result: MethodChannel.Result) {
        try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:${activity.packageName}")
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(intent)
            result.success(null)
        } catch (e: Exception) {
            result.error("INTERNAL", e.message, null)
        }
    }

    private fun hasPermission(treeUri: String): Boolean {
        val uri = Uri.parse(treeUri)
        return activity.contentResolver.persistedUriPermissions.any {
            it.uri == uri && it.isWritePermission
        }
    }

    private fun childDocs(parentDocUri: String): List<Map<String, Any?>> {
        val parent = asDocumentUri(Uri.parse(parentDocUri))
        val docId = DocumentsContract.getDocumentId(parent)
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(parent, docId)
        val result = mutableListOf<Map<String, Any?>>()
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_FLAGS
        )
        activity.contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0) ?: continue
                val name = cursor.getString(1) ?: continue
                val mime = cursor.getString(2) ?: ""
                val size = if (cursor.isNull(3)) 0L else cursor.getLong(3)
                val flags = if (cursor.isNull(4)) 0 else cursor.getInt(4)
                val uri = DocumentsContract.buildDocumentUriUsingTree(parent, id)
                result.add(
                    mapOf(
                        "name" to name,
                        "uri" to uri.toString(),
                        "isDir" to (mime == DocumentsContract.Document.MIME_TYPE_DIR),
                        "size" to size,
                        "virtual" to
                            ((flags and DocumentsContract.Document.FLAG_VIRTUAL_DOCUMENT) != 0)
                    )
                )
            }
        }
        return result
    }

    private fun createDir(parentDocUri: String, name: String): String {
        val parent = asDocumentUri(Uri.parse(parentDocUri))
        val created = DocumentsContract.createDocument(
            activity.contentResolver,
            parent,
            DocumentsContract.Document.MIME_TYPE_DIR,
            name
        ) ?: throw IOException("createDocument returned null")
        return created.toString()
    }

    private fun createFile(parentDocUri: String, name: String): Map<String, Any?> {
        val parent = asDocumentUri(Uri.parse(parentDocUri))
        val created = DocumentsContract.createDocument(
            activity.contentResolver,
            parent,
            "application/octet-stream",
            name
        ) ?: throw IOException("createDocument returned null")
        val actual = displayName(created) ?: name
        if (!actual.equals(name, ignoreCase = true)) {
            try {
                DocumentsContract.deleteDocument(activity.contentResolver, created)
            } catch (_: Exception) {
            }
            throw IOException("provider renamed document to $actual")
        }
        return mapOf("uri" to created.toString(), "name" to actual)
    }

    private fun openWrite(docUri: String): Int {
        val uri = Uri.parse(docUri)
        val stream = activity.contentResolver.openOutputStream(uri, "wt")
            ?: throw IOException("openOutputStream returned null")
        val handle = nextHandle++
        handles[handle] = stream
        return handle
    }

    private fun write(handle: Int, bytes: ByteArray) {
        val stream = handles[handle] ?: throw IOException("unknown handle $handle")
        stream.write(bytes)
    }

    private fun closeWrite(handle: Int) {
        val stream = handles.remove(handle) ?: return
        stream.flush()
        stream.close()
    }

    private fun sha256(docUri: String): String {
        val uri = Uri.parse(docUri)
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(1024 * 1024)
        activity.contentResolver.openInputStream(uri)?.use { input ->
            while (true) {
                val read = input.read(buffer)
                if (read <= 0) break
                digest.update(buffer, 0, read)
            }
        } ?: throw IOException("openInputStream returned null")
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun rename(docUri: String, newName: String): Map<String, Any?> {
        val uri = Uri.parse(docUri)
        val renamed = DocumentsContract.renameDocument(
            activity.contentResolver,
            uri,
            newName
        ) ?: throw IOException("renameDocument returned null")
        val actual = displayName(renamed) ?: newName
        if (!actual.equals(newName, ignoreCase = true)) {
            throw IOException("provider renamed document to $actual")
        }
        return mapOf("uri" to renamed.toString(), "name" to actual)
    }

    private fun delete(docUri: String) {
        try {
            DocumentsContract.deleteDocument(activity.contentResolver, Uri.parse(docUri))
        } catch (_: FileNotFoundException) {
            // already gone
        }
    }

    private fun freeBytes(treeUri: String): Long {
        // §16.5: 트리에 임시 문서를 만들 수 없는 provider도 있어 StatFs로 넘어간다.
        try {
            val tree = asDocumentUri(Uri.parse(treeUri))
            val name = ".fdtmp-space-${Random.nextInt(0, 1 shl 24).toString(16)}"
            val temp = DocumentsContract.createDocument(
                activity.contentResolver,
                tree,
                "application/octet-stream",
                name
            )
            if (temp != null) {
                try {
                    activity.contentResolver.openFileDescriptor(temp, "w")?.use { descriptor ->
                        val stat = Os.fstatvfs(descriptor.fileDescriptor)
                        val bytes = stat.f_bavail * stat.f_frsize
                        if (bytes > 0) return bytes
                    }
                } finally {
                    try {
                        DocumentsContract.deleteDocument(activity.contentResolver, temp)
                    } catch (_: Exception) {
                    }
                }
            }
        } catch (_: Exception) {
            // 아래 StatFs 경로로 넘어간다.
        }
        return statFsFreeBytes(treeUri)
    }

    private fun statFsFreeBytes(treeUri: String): Long {
        val docId = try {
            DocumentsContract.getTreeDocumentId(Uri.parse(treeUri))
        } catch (_: Exception) {
            return 0L
        }
        val volumeId = docId.substringBefore(':')
        val manager = activity.getSystemService(Context.STORAGE_SERVICE) as? StorageManager
            ?: return 0L
        val volume = manager.storageVolumes.firstOrNull { candidate ->
            if (volumeId == "primary") {
                candidate.isPrimary
            } else {
                candidate.uuid?.equals(volumeId, ignoreCase = true) == true
            }
        } ?: return 0L
        val path = volume.directory?.absolutePath ?: return 0L
        return try {
            StatFs(path).availableBytes
        } catch (_: Exception) {
            0L
        }
    }

    /**
     * Tree URIs must be converted to document URIs for DocumentProvider calls.
     * `isTreeUri` also returns true for tree-based document URIs
     * (`…/tree/<id>/document/<id>`), so check the segment count instead: only a
     * bare tree URI has exactly two. Converting a document URI would resolve to
     * the tree root and flatten every write into it.
     */
    private fun asDocumentUri(uri: Uri): Uri {
        val segments = uri.pathSegments
        return if (segments.size == 2 && segments[0] == "tree") {
            DocumentsContract.buildDocumentUriUsingTree(
                uri,
                DocumentsContract.getTreeDocumentId(uri)
            )
        } else {
            uri
        }
    }

    private fun displayName(uri: Uri): String? {
        activity.contentResolver.query(
            uri,
            arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null,
            null,
            null
        )?.use { cursor ->
            if (cursor.moveToFirst()) return cursor.getString(0)
        }
        return null
    }

    private fun treeLabel(uri: Uri): String {
        val docId = try {
            DocumentsContract.getTreeDocumentId(uri)
        } catch (_: Exception) {
            return uri.toString()
        }
        val parts = docId.split(":", limit = 2)
        val volume = if (parts[0] == "primary") "내장 저장공간" else parts[0]
        val path = if (parts.size > 1) parts[1] else ""
        return if (path.isEmpty()) volume else "$volume/$path"
    }

    private fun isNoSpace(e: IOException): Boolean {
        val message = e.message ?: return false
        return message.contains("ENOSPC", ignoreCase = true) ||
            message.contains("No space left", ignoreCase = true) ||
            message.contains("space", ignoreCase = true)
    }
}
