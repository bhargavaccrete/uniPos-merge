package com.accrete.billberrylite

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val classicBtExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var customerDisplay: CustomerDisplayController? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        customerDisplay?.dispose()
        customerDisplay =
            CustomerDisplayController(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CLASSIC_BT_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "findBuiltInPrinter") {
                    result.success(findBuiltInPrinterAddress())
                    return@setMethodCallHandler
                }
                if (call.method != "print") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val address = call.argument<String>("address")
                val bytes = call.argument<ByteArray>("bytes")
                if (address.isNullOrEmpty() || bytes == null) {
                    result.error("BAD_ARGS", "address and bytes are required", null)
                    return@setMethodCallHandler
                }
                classicBtExecutor.execute {
                    val outcome = printViaSpp(address, bytes)
                    mainHandler.post { result.success(outcome) }
                }
            }
    }

    // Address of the paired built-in POS printer, or null. Vendors name the
    // virtual device differently ("InnerPrinter", "Inner Printer", "Built-in
    // Printer", ...), so match on name fragments or the fixed virtual address.
    private fun findBuiltInPrinterAddress(): String? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return null
        }
        return try {
            val bonded = BluetoothAdapter.getDefaultAdapter()?.bondedDevices ?: return null
            bonded.firstOrNull { isBuiltInPrinter(it) }?.address
        } catch (_: SecurityException) {
            null
        }
    }

    private fun isBuiltInPrinter(device: BluetoothDevice): Boolean {
        if (device.address.equals(VIRTUAL_PRINTER_ADDRESS, ignoreCase = true)) return true
        val name = (device.name ?: return false).lowercase().replace(Regex("[^a-z]"), "")
        return BUILT_IN_NAME_FRAGMENTS.any { name.contains(it) }
    }

    // Returns "ok", "not_classic", "no_permission", "no_adapter" or "failed: <reason>".
    // Anything but "ok" lets the Dart side fall back to the BLE path.
    private fun printViaSpp(address: String, bytes: ByteArray): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return "no_permission"
        }
        val adapter = BluetoothAdapter.getDefaultAdapter() ?: return "no_adapter"
        if (!BluetoothAdapter.checkBluetoothAddress(address)) return "not_classic"
        val device = adapter.getRemoteDevice(address)
        // Built-in printers can report LE (e.g. Landi C20 Pro "Inner Printer")
        // yet still accept SPP, so only skip LE devices that are not built-in.
        if (device.type == BluetoothDevice.DEVICE_TYPE_LE && !isBuiltInPrinter(device)) {
            return "not_classic"
        }

        try {
            adapter.cancelDiscovery()
        } catch (_: SecurityException) {
        }

        var socket: BluetoothSocket? = null
        return try {
            socket = connectSpp(device)
            val out = socket.outputStream
            var offset = 0
            while (offset < bytes.size) {
                val len = minOf(CHUNK_SIZE, bytes.size - offset)
                out.write(bytes, offset, len)
                offset += len
            }
            out.flush()
            // Closing right after write can drop the tail of the job on some printers.
            Thread.sleep(SETTLE_MS + bytes.size / 20L)
            "ok"
        } catch (e: Exception) {
            "failed: ${e.message}"
        } finally {
            try {
                socket?.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun connectSpp(device: BluetoothDevice): BluetoothSocket {
        val secure = device.createRfcommSocketToServiceRecord(SPP_UUID)
        return try {
            secure.connect()
            secure
        } catch (e: Exception) {
            try {
                secure.close()
            } catch (_: Exception) {
            }
            val insecure = device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
            insecure.connect()
            insecure
        }
    }

    override fun onDestroy() {
        customerDisplay?.dispose()
        customerDisplay = null
        classicBtExecutor.shutdown()
        super.onDestroy()
    }

    companion object {
        private const val CLASSIC_BT_CHANNEL = "billberry/classic_bt"
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        // Lowercase, letters only. Add a fragment here when a new terminal names
        // its built-in printer differently.
        private val BUILT_IN_NAME_FRAGMENTS = listOf(
            "innerprinter",
            "builtinprinter",
            "internalprinter",
            "embeddedprinter",
            "virtualprinter",
        )
        private const val VIRTUAL_PRINTER_ADDRESS = "00:11:22:33:44:55"
        private const val CHUNK_SIZE = 1024
        private const val SETTLE_MS = 300L
    }
}
