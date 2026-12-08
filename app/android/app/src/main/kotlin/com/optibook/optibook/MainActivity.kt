package com.optibook.optibook

import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.MediaStore
import java.io.IOException
import android.view.WindowManager
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is required by local_auth (fingerprint / PIN prompt).
class MainActivity : FlutterFragmentActivity() {
    private var pendingContact: MethodChannel.Result? = null

    // Android's own contact chooser. The person picks one phone number and only that
    // entry is shared with the app, so no READ_CONTACTS permission is needed.
    private val pickPhone = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { res ->
        val result = pendingContact ?: return@registerForActivityResult
        pendingContact = null
        val uri = res.data?.data
        if (res.resultCode != RESULT_OK || uri == null) {
            result.success(null) // closed without choosing
            return@registerForActivityResult
        }
        try {
            contentResolver.query(uri, arrayOf(Phone.NUMBER, Phone.DISPLAY_NAME), null, null, null).use { c ->
                if (c != null && c.moveToFirst()) {
                    result.success(mapOf("number" to c.getString(0), "name" to c.getString(1)))
                } else {
                    result.success(null)
                }
            }
        } catch (e: Exception) {
            result.error("contact", e.message, null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // "Hide in recent apps": FLAG_SECURE blanks the app in the task switcher and blocks screenshots.
        MethodChannel(messenger, "optibook/window").setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    if (call.argument<Boolean>("secure") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Bills saved to the phone's Downloads folder (Downloads/OptiBook), where the
        // Files app and WhatsApp's file picker find them. Android 10 and newer only: there
        // the app adds its own files to Downloads without any storage permission. On
        // older phones this answers null and the app offers the share sheet instead.
        MethodChannel(messenger, "optibook/files").setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToDownloads" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    val name = call.argument<String>("name")
                    val bytes = call.argument<ByteArray>("bytes")
                    val mime = call.argument<String>("mime") ?: "application/pdf"
                    if (name == null || bytes == null) {
                        result.error("args", "A name and the file's bytes are needed", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val values = ContentValues().apply {
                            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                            put(MediaStore.MediaColumns.MIME_TYPE, mime)
                            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/OptiBook")
                            // Hidden from other apps until it's completely written.
                            put(MediaStore.MediaColumns.IS_PENDING, 1)
                        }
                        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                            ?: throw IOException("Downloads isn't available")
                        try {
                            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                                ?: throw IOException("Couldn't write the file")
                            values.clear()
                            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                            contentResolver.update(uri, values, null, null)
                        } catch (e: Exception) {
                            contentResolver.delete(uri, null, null) // no half-written file left behind
                            throw e
                        }
                        // A file with the same name already there is kept; Android
                        // names this one "INV-0038 (1).pdf". Report the name it got.
                        var saved = name
                        contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                            if (c.moveToFirst()) saved = c.getString(0)
                        }
                        result.success(mapOf("uri" to uri.toString(), "name" to saved))
                    } catch (e: Exception) {
                        result.error("save", e.message, null)
                    }
                }
                "open" -> {
                    val uri = call.argument<String>("uri")
                    val mime = call.argument<String>("mime") ?: "application/pdf"
                    if (uri == null) {
                        result.error("args", "No file to open", null)
                        return@setMethodCallHandler
                    }
                    try {
                        startActivity(
                            Intent(Intent.ACTION_VIEW)
                                .setDataAndType(Uri.parse(uri), mime)
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        )
                        result.success(true)
                    } catch (e: ActivityNotFoundException) {
                        result.success(false) // no app on the phone opens PDFs
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "optibook/contacts").setMethodCallHandler { call, result ->
            when (call.method) {
                "pickPhone" -> {
                    if (pendingContact != null) {
                        result.error("busy", "The contact chooser is already open", null)
                        return@setMethodCallHandler
                    }
                    pendingContact = result
                    try {
                        pickPhone.launch(Intent(Intent.ACTION_PICK, Phone.CONTENT_URI))
                    } catch (e: ActivityNotFoundException) {
                        pendingContact = null
                        result.error("no-contacts-app", "No contacts app on this phone", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
