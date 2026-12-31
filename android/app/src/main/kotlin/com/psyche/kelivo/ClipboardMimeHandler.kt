package com.psyche.kelivo

import android.content.ClipboardManager
import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodChannel

/** Metadata and first-item text/URI access for `app.clipboard_mime`. */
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
