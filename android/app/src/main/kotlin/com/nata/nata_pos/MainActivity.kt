package com.nata.nata_pos

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val SCANNER_SOUND_CHANNEL = "com.nata.nata_pos/scanner_sound"
        private const val BLUETOOTH_PERM_CHANNEL = "com.nata.nata_pos/bluetooth_permissions"
        private const val REQ_BLUETOOTH_PERMISSIONS = 4102
    }

    private var toneGenerator: ToneGenerator? = null
    private var pendingBluetoothPermResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SCANNER_SOUND_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "playBeep" -> {
                    try {
                        val gen = toneGenerator ?: ToneGenerator(
                            AudioManager.STREAM_MUSIC,
                            100
                        ).also { toneGenerator = it }
                        gen.startTone(ToneGenerator.TONE_PROP_BEEP, 120)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BLUETOOTH_PERM_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermissions" -> handleRequestBluetoothPermissions(result)
                "openAppSettings" -> {
                    try {
                        val intent = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null)
                        )
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun handleRequestBluetoothPermissions(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            result.success(true)
            return
        }

        val requiredPerms = arrayOf(
            Manifest.permission.BLUETOOTH_CONNECT,
            Manifest.permission.BLUETOOTH_SCAN
        )
        val missing = requiredPerms.filter {
            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            result.success(true)
            return
        }

        // Jika ada permintaan sebelumnya yang belum selesai, tutup dengan aman
        pendingBluetoothPermResult?.success(false)
        pendingBluetoothPermResult = result
        ActivityCompat.requestPermissions(
            this,
            missing.toTypedArray(),
            REQ_BLUETOOTH_PERMISSIONS
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == REQ_BLUETOOTH_PERMISSIONS) {
            val pending = pendingBluetoothPermResult
            pendingBluetoothPermResult = null
            if (pending != null) {
                val allGranted = grantResults.isNotEmpty() &&
                    grantResults.all { it == PackageManager.PERMISSION_GRANTED }
                pending.success(allGranted)
                return
            }
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        pendingBluetoothPermResult?.success(false)
        pendingBluetoothPermResult = null
        toneGenerator?.release()
        toneGenerator = null
        super.onDestroy()
    }
}
