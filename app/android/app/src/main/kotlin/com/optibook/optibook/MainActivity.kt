package com.optibook.optibook

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.ContactsContract.CommonDataKinds.Phone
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
