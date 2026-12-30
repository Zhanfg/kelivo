package com.psyche.kelivo

import android.content.ClipboardManager
import android.content.Context
import io.flutter.plugin.common.MethodChannel

/** Metadata and first-item text/URI access for `app.clipboard_mime`. */
class ClipboardMimeHandler(context: Context) {
    private val clipboard =
        context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    fun handle(call: MethodChannel.MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "describe" -> result.success(describe())
            "readUri" -> result.success(readUri())
            "readHtml" -> result.success(readHtml())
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
}
