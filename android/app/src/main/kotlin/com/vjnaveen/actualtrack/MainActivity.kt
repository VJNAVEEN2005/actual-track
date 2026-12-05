package com.vjnaveen.actualtrack

import android.Manifest
import android.content.pm.PackageManager
import android.provider.Telephony
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FragmentActivity: needed by local_auth for the fingerprint / face prompt.
class MainActivity : FlutterFragmentActivity() {
    private var pendingPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Bank SMS reader: only reads the inbox when the user taps "Read bank SMS".
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "actualtrack/sms").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(smsGranted())
                "requestPermission" -> {
                    if (smsGranted()) {
                        result.success(true)
                    } else {
                        pendingPermission?.success(false)
                        pendingPermission = result
                        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.READ_SMS), SMS_REQUEST)
                    }
                }
                "inbox" -> {
                    if (!smsGranted()) {
                        result.error("denied", "SMS permission not granted", null)
                    } else {
                        val since = (call.argument<Number>("since") ?: 0).toLong()
                        Thread {
                            val rows = try { readInbox(since) } catch (e: Exception) { null }
                            runOnUiThread {
                                if (rows == null) result.error("read_failed", "Could not read SMS", null) else result.success(rows)
                            }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun smsGranted() =
        ContextCompat.checkSelfPermission(this, Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

    private fun readInbox(since: Long): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE),
            "${Telephony.Sms.DATE} >= ?",
            arrayOf(since.toString()),
            "${Telephony.Sms.DATE} DESC",
        )?.use { c ->
            while (c.moveToNext() && out.size < 3000) {
                out.add(
                    mapOf(
                        "id" to c.getLong(0).toString(),
                        "address" to (c.getString(1) ?: ""),
                        "body" to (c.getString(2) ?: ""),
                        "date" to c.getLong(3),
                    ),
                )
            }
        }
        return out
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SMS_REQUEST) {
            pendingPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingPermission = null
        }
    }

    companion object {
        private const val SMS_REQUEST = 4711
    }
}
