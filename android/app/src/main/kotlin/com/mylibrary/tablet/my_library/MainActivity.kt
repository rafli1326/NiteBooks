package com.mylibrary.tablet.my_library

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val channelName = "com.mylibrary.tablet/open_file"
    private var methodChannel: MethodChannel? = null
    private var pendingFilePath: String? = null

    companion object {
        private val SUPPORTED_EXTENSIONS = setOf("pdf", "epub", "cbz", "cbr")

        fun isSupportedEbook(nameOrPath: String?): Boolean {
            if (nameOrPath == null) return false
            val ext = nameOrPath.substringAfterLast('.', "").lowercase()
            return SUPPORTED_EXTENSIONS.contains(ext)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "getInitialFile") {
                    val path = pendingFilePath
                    pendingFilePath = null
                    result.success(path)
                } else {
                    result.notImplemented()
                }
            }
        }

        // Pending file is retrieved by Flutter via getInitialFile() method call.
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        if (action == Intent.ACTION_VIEW || action == Intent.ACTION_EDIT) {
            val uri = intent.data ?: return
            val resolvedPath = resolveUriToFile(uri)
            if (resolvedPath != null && isSupportedEbook(resolvedPath)) {
                pendingFilePath = resolvedPath
                methodChannel?.invokeMethod("onOpenFile", resolvedPath)
            }
        }
    }

    private fun resolveUriToFile(uri: Uri): String? {
        try {
            // 1. Direct file:// scheme
            if (uri.scheme == "file") {
                val path = uri.path
                if (path != null) {
                    val directFile = File(path)
                    if (directFile.exists() && directFile.canRead() && isSupportedEbook(directFile.name)) {
                        return directFile.absolutePath
                    }
                    val decodedFile = File(Uri.decode(path))
                    if (decodedFile.exists() && decodedFile.canRead() && isSupportedEbook(decodedFile.name)) {
                        return decodedFile.absolutePath
                    }
                }
                return null
            }

            // 2. Check if content URI embeds a real readable storage path
            val rawUriString = Uri.decode(uri.toString())
            if (rawUriString.contains("/storage/emulated/0/")) {
                val candidatePath = rawUriString.substring(rawUriString.indexOf("/storage/emulated/0/"))
                val candidateFile = File(candidatePath)
                if (candidateFile.exists() && candidateFile.canRead() && isSupportedEbook(candidateFile.name)) {
                    val canonicalPath = try { candidateFile.canonicalPath } catch (_: Exception) { null }
                    if (canonicalPath != null && canonicalPath.startsWith("/storage/emulated/0/") && isSupportedEbook(File(canonicalPath).name)) {
                        return canonicalPath
                    }
                }
            }

            // 3. Fallback: stream through ContentResolver into app cache
            val contentResolver = applicationContext.contentResolver
            var displayName: String? = null

            if (uri.scheme == "content") {
                try {
                    val cursor = contentResolver.query(
                        uri,
                        arrayOf(OpenableColumns.DISPLAY_NAME),
                        null,
                        null,
                        null
                    )
                    cursor?.use {
                        if (it.moveToFirst()) {
                            val idx = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (idx >= 0) {
                                displayName = it.getString(idx)
                            }
                        }
                    }
                } catch (_: Exception) {
                }
            }

            if (displayName.isNullOrBlank()) {
                displayName = uri.lastPathSegment?.let { File(it).name }
            }

            if (displayName.isNullOrBlank()) {
                return null
            }

            var cleanName = displayName.replace("[/\\\\:*?\"<>|]".toRegex(), "_").trim()
            if (cleanName.isBlank()) {
                return null
            }

            if (!cleanName.contains(".")) {
                val mime = contentResolver.getType(uri)
                val ext = when (mime) {
                    "application/pdf" -> ".pdf"
                    "application/epub+zip" -> ".epub"
                    "application/x-cbz", "application/vnd.comicbook+zip" -> ".cbz"
                    "application/x-cbr", "application/vnd.comicbook-rar" -> ".cbr"
                    else -> null
                } ?: return null // Reject non-ebook MIME
                cleanName += ext
            } else if (!isSupportedEbook(cleanName)) {
                // Reject non-ebook extension
                return null
            }

            val cacheDir = File(applicationContext.cacheDir, "opened_books")
            if (!cacheDir.exists()) {
                cacheDir.mkdirs()
            } else {
                // Prune cache files if more than 10 exist
                try {
                    val cachedFiles = cacheDir.listFiles()
                    if (cachedFiles != null && cachedFiles.size > 10) {
                        cachedFiles.sortBy { it.lastModified() }
                        for (i in 0 until (cachedFiles.size - 10)) {
                            cachedFiles[i].delete()
                        }
                    }
                } catch (_: Exception) {}
            }

            val outFile = File(cacheDir, cleanName)
            val maxBytes = 250L * 1024L * 1024L // 250 MB max to prevent disk exhaustion DoS
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    val buffer = ByteArray(8192)
                    var bytesCopied = 0L
                    var read = input.read(buffer)
                    while (read >= 0) {
                        bytesCopied += read
                        if (bytesCopied > maxBytes) {
                            output.close()
                            outFile.delete()
                            throw SecurityException("Incoming file exceeds maximum allowed size (250MB)")
                        }
                        output.write(buffer, 0, read)
                        read = input.read(buffer)
                    }
                }
            }

            return if (outFile.exists() && outFile.length() > 0 && isSupportedEbook(outFile.name)) {
                outFile.absolutePath
            } else {
                null
            }
        } catch (e: Exception) {
            e.printStackTrace()
            return null
        }
    }
}
