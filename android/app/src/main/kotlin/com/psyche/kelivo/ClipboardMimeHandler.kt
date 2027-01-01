package com.psyche.kelivo

import android.content.ClipboardManager
import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodChannel

/** Metadata, first-item text/URI access and bounded content reads for `app.clipboard_mime`. */
class ClipboardMimeHandler(context: Context) {
    private val appContext = context.applicationContext
    private val clipboard =
        appContext.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    fun handle(call: MethodChannel.MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "describe" -> result.success(describe())
            "readUri" -> result.success(readUri())
            "readHtml" -> result.success(readHtml())
            "readImageMeta" -> result.success(readMeta(image = true))
            "readFileMeta" -> result.success(readMeta(image = false))
            "readImageContent" -> result.success(readContent(image = true))
            "readFileContent" -> result.success(readContent(image = false))
            else -> result.notImplemented()
        }
    }

    private fun describe(): Map<String, Any> {
        val clip = clipboard.primaryClip
        if (clip == null || clip.itemCount == 0) {
            return mapOf("mimeTypes" to emptyList<String>())
        }
        val description = clipboard.primaryClipDescription
        if (description == null) {
            return mapOf("mimeTypes" to emptyList<String>())
        }
        val mimeTypes = (0 until description.mimeTypeCount).mapNotNull {
            description.getMimeType(it)
        }
        return mapOf("mimeTypes" to mimeTypes)
    }

    private fun readUri(): String? {
        val clip = clipboard.primaryClip ?: return null
        if (clip.itemCount == 0) return null
        return clip.getItemAt(0).uri?.toString()
    }

    private fun readHtml(): String? {
        val clip = clipboard.primaryClip ?: return null
        if (clip.itemCount == 0) return null
        return clip.getItemAt(0).htmlText
    }

    private fun readMeta(image: Boolean): Map<String, Any>? {
        val uri = firstClipUri() ?: return null
        return readMeta(uri, image)
    }

    private fun readMeta(uri: Uri, image: Boolean): Map<String, Any> {
        val metadata = linkedMapOf<String, Any>()
        resolveMimeType(uri)?.let { metadata["mimeType"] = it }
        resolveSize(uri)?.let { metadata["size"] = it }
        if (image) {
            resolveDimensions(uri)?.let { (width, height) ->
                metadata["width"] = width
                metadata["height"] = height
            }
        } else {
            resolveDisplayName(uri)?.let { metadata["displayName"] = it }
        }
        return metadata
    }

    private fun readContent(image: Boolean): Map<String, Any>? {
        val uri = firstClipUri() ?: return null
        return try {
            val metadata = readMeta(uri, image)
            val declaredSize = (metadata["size"] as? Number)?.toLong()
            if (declaredSize != null && declaredSize > MAX_CONTENT_BYTES) {
                metadata["tooLarge"] = true
                return metadata
            }
            val stream =
                appContext.contentResolver.openInputStream(uri) ?: return null
            val bytes = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(READ_CHUNK_BYTES)
            var total = 0
            stream.use { input ->
                while (total <= MAX_CONTENT_BYTES) {
                    val remaining = MAX_CONTENT_BYTES + 1 - total
                    val read = input.read(buffer, 0, minOf(buffer.size, remaining))
                    if (read < 0) break
                    total += read
                    bytes.write(buffer, 0, read)
                }
            }
            if (total > MAX_CONTENT_BYTES) {
                metadata["tooLarge"] = true
            } else {
                metadata["bytes"] = bytes.toByteArray()
            }
            metadata
        } catch (_: Exception) {
            null
        }
    }

    private companion object {
        const val MAX_CONTENT_BYTES = 4 * 1024 * 1024
        const val READ_CHUNK_BYTES = 8 * 1024
    }

    private fun firstClipUri(): Uri? = try {
        val clip = clipboard.primaryClip
        if (clip == null || clip.itemCount == 0) null else clip.getItemAt(0).uri
    } catch (_: Exception) {
        null
    }

    private fun resolveMimeType(uri: Uri): String? = try {
        appContext.contentResolver.getType(uri)
    } catch (_: Exception) {
        null
    }

    private fun resolveSize(uri: Uri): Long? {
        val queried = queryLong(uri, OpenableColumns.SIZE)
        if (queried != null && queried >= 0) return queried
        return try {
            appContext.contentResolver.openAssetFileDescriptor(uri, "r")?.use { descriptor ->
                descriptor.length.takeIf { it >= 0 }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        val name = queryString(uri, OpenableColumns.DISPLAY_NAME)
        return if (name.isNullOrEmpty()) null else name
    }

    private fun resolveDimensions(uri: Uri): Pair<Int, Int>? = try {
        appContext.contentResolver.openInputStream(uri)?.use { stream ->
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeStream(stream, null, options)
            if (options.outWidth > 0 && options.outHeight > 0) {
                options.outWidth to options.outHeight
            } else {
                null
            }
        }
    } catch (_: Exception) {
        null
    }

    private fun queryLong(uri: Uri, column: String): Long? = try {
        appContext.contentResolver.query(
            uri,
            arrayOf(column),
            null,
            null,
            null,
        )?.use { cursor ->
            if (!cursor.moveToFirst()) return@use null
            val index = cursor.getColumnIndex(column)
            if (index < 0 || cursor.isNull(index)) null else cursor.getLong(index)
        }
    } catch (_: Exception) {
        null
    }

    private fun queryString(uri: Uri, column: String): String? = try {
        appContext.contentResolver.query(
            uri,
            arrayOf(column),
            null,
            null,
            null,
        )?.use { cursor ->
            if (!cursor.moveToFirst()) return@use null
            val index = cursor.getColumnIndex(column)
            if (index < 0 || cursor.isNull(index)) null else cursor.getString(index)
        }
    } catch (_: Exception) {
        null
    }
}
