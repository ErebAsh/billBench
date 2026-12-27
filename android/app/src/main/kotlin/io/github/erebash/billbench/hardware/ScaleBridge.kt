// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

package io.github.erebash.billbench.hardware

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.PendingIntent
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Native Android BLE GATT + USB Host OTG bridge for digital weighing scales (`Phase 108`).
 * Exposes `billbench/ble_scale`, `billbench/ble_scale_stream`,
 * `billbench/usb_scale`, and `billbench/usb_scale_stream`.
 */
class ScaleBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val mainHandler = Handler(Looper.getMainLooper())

    private val bleMethodChannel = MethodChannel(messenger, "billbench/ble_scale")
    private val bleEventChannel = EventChannel(messenger, "billbench/ble_scale_stream")
    private val usbMethodChannel = MethodChannel(messenger, "billbench/usb_scale")
    private val usbEventChannel = EventChannel(messenger, "billbench/usb_scale_stream")

    private var bleEventSink: EventChannel.EventSink? = null
    private var usbEventSink: EventChannel.EventSink? = null

    private var pendingBlePermResult: MethodChannel.Result? = null
    private var pendingUsbPermResult: MethodChannel.Result? = null
    private var pendingUsbPermDeviceName: String? = null

    private var activeGatt: BluetoothGatt? = null
    private var writeCharacteristic: BluetoothGattCharacteristic? = null
    private var activeScanCallback: ScanCallback? = null

    private var usbConnection: UsbDeviceConnection? = null
    private var usbInterface: UsbInterface? = null
    private var usbInEndpoint: UsbEndpoint? = null
    private var usbOutEndpoint: UsbEndpoint? = null
    private var openedUsbDeviceName: String? = null
    private val usbReading = AtomicBoolean(false)
    private var usbReadThread: Thread? = null
    private var usbReceiverRegistered = false

    private val usbReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                ACTION_USB_PERMISSION -> {
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    val pending = pendingUsbPermResult
                    pendingUsbPermResult = null
                    pendingUsbPermDeviceName = null
                    pending?.success(granted)
                }

                UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                    val detached: UsbDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
                    }
                    if (detached != null &&
                        openedUsbDeviceName != null &&
                        detached.deviceName == openedUsbDeviceName
                    ) {
                        closeUsbInternal(notifyDetached = true)
                    }
                }
            }
        }
    }

    init {
        bleMethodChannel.setMethodCallHandler { call, result -> handleBleMethod(call, result) }
        usbMethodChannel.setMethodCallHandler { call, result -> handleUsbMethod(call, result) }

        bleEventChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                bleEventSink = events
            }

            override fun onCancel(arguments: Any?) {
                bleEventSink = null
            }
        })

        usbEventChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                usbEventSink = events
            }

            override fun onCancel(arguments: Any?) {
                usbEventSink = null
            }
        })

        registerUsbReceiver()
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_BLE_PERMS) return false
        val pending = pendingBlePermResult ?: return true
        pendingBlePermResult = null
        val allGranted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        if (allGranted) {
            pending.success(checkBlePermissionState())
        } else {
            val permanentlyDenied = permissions.any { perm ->
                !ActivityCompat.shouldShowRequestPermissionRationale(activity, perm)
            }
            pending.success(if (permanentlyDenied) "permanentlyDenied" else "denied")
        }
        return true
    }

    fun dispose() {
        stopBleScan()
        disconnectBleInternal(notify = false)
        closeUsbInternal(notifyDetached = false)
        if (usbReceiverRegistered) {
            runCatching { activity.unregisterReceiver(usbReceiver) }
            usbReceiverRegistered = false
        }
        bleMethodChannel.setMethodCallHandler(null)
        usbMethodChannel.setMethodCallHandler(null)
        bleEventChannel.setStreamHandler(null)
        usbEventChannel.setStreamHandler(null)
    }

    private fun handleBleMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkPermissions" -> result.success(checkBlePermissionState())
            "requestPermissions" -> requestBlePermissions(result)
            "scanDevices" -> {
                val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 4000L)
                    .coerceIn(1000L, 12000L)
                scanBleDevices(timeoutMs, result)
            }

            "connect" -> {
                val deviceId = call.argument<String>("deviceId")
                val serviceUuid = call.argument<String>("serviceUuid")
                if (deviceId.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Missing deviceId", null)
                } else {
                    connectBleDevice(deviceId, serviceUuid, result)
                }
            }

            "disconnect" -> {
                disconnectBleInternal(notify = false)
                result.success(null)
            }

            "writeCommand" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.error("INVALID_ARGS", "Missing command bytes", null)
                } else {
                    writeBleCommand(bytes, result)
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun requiredBlePermissions(): Array<String> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            )
        } else {
            arrayOf(
                Manifest.permission.BLUETOOTH,
                Manifest.permission.BLUETOOTH_ADMIN,
            )
        }
    }

    private fun hasBlePermissions(): Boolean {
        return requiredBlePermissions().all { perm ->
            ContextCompat.checkSelfPermission(activity, perm) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun bluetoothAdapter(): BluetoothAdapter? {
        val mgr = activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return mgr?.adapter
    }

    private fun checkBlePermissionState(): String {
        if (!hasBlePermissions()) return "denied"
        val adapter = bluetoothAdapter() ?: return "bluetoothOff"
        return if (adapter.isEnabled) "granted" else "bluetoothOff"
    }

    private fun requestBlePermissions(result: MethodChannel.Result) {
        if (hasBlePermissions()) {
            result.success(checkBlePermissionState())
            return
        }
        pendingBlePermResult = result
        ActivityCompat.requestPermissions(activity, requiredBlePermissions(), REQUEST_BLE_PERMS)
    }

    @SuppressLint("MissingPermission")
    private fun scanBleDevices(timeoutMs: Long, result: MethodChannel.Result) {
        if (!hasBlePermissions()) {
            result.error("PERMISSION_DENIED", "Bluetooth permission not granted.", null)
            return
        }
        val adapter = bluetoothAdapter()
        val scanner = adapter?.bluetoothLeScanner
        if (adapter == null || !adapter.isEnabled || scanner == null) {
            result.error("BLUETOOTH_OFF", "Bluetooth adapter is disabled.", null)
            return
        }

        stopBleScan()
        val found = ConcurrentHashMap<String, Map<String, Any?>>()
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, scanResult: ScanResult) {
                val device = scanResult.device ?: return
                val address = device.address ?: return
                val uuids = scanResult.scanRecord?.serviceUuids?.map { it.uuid.toString().lowercase() }
                    ?: emptyList()
                val matchedService = uuids.firstOrNull { it in SUPPORTED_BLE_SERVICES }
                val deviceName = scanResult.scanRecord?.deviceName ?: device.name ?: "BLE Scale"
                found[address] = mapOf(
                    "id" to address,
                    "name" to deviceName,
                    "serviceUuid" to matchedService,
                )
            }
        }
        activeScanCallback = callback
        try {
            scanner.startScan(callback)
        } catch (e: SecurityException) {
            activeScanCallback = null
            result.error("PERMISSION_DENIED", e.message, null)
            return
        }

        mainHandler.postDelayed({
            stopBleScan()
            result.success(found.values.toList())
        }, timeoutMs)
    }

    @SuppressLint("MissingPermission")
    private fun stopBleScan() {
        val cb = activeScanCallback ?: return
        activeScanCallback = null
        runCatching {
            bluetoothAdapter()?.bluetoothLeScanner?.stopScan(cb)
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectBleDevice(
        deviceId: String,
        preferredServiceUuid: String?,
        result: MethodChannel.Result,
    ) {
        if (!hasBlePermissions()) {
            result.error("PERMISSION_DENIED", "Bluetooth permission not granted.", null)
            return
        }
        val adapter = bluetoothAdapter()
        if (adapter == null || !adapter.isEnabled) {
            result.error("BLUETOOTH_OFF", "Bluetooth is turned off.", null)
            return
        }

        stopBleScan()
        disconnectBleInternal(notify = false)

        val remoteDevice = runCatching { adapter.getRemoteDevice(deviceId) }.getOrNull()
        if (remoteDevice == null) {
            result.error("DEVICE_NOT_FOUND", "Invalid BLE device address.", null)
            return
        }

        var completed = false
        val gattCallback = object : BluetoothGattCallback() {
            override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
                if (newState == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                    gatt.discoverServices()
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    disconnectBleInternal(notify = true)
                    if (!completed) {
                        completed = true
                        mainHandler.post {
                            result.error("CONNECT_FAILED", "BLE scale disconnected (status=$status).", null)
                        }
                    }
                }
            }

            override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    if (!completed) {
                        completed = true
                        mainHandler.post {
                            result.error("DISCOVERY_FAILED", "Service discovery failed ($status).", null)
                        }
                    }
                    return
                }

                val notifyChar = selectNotifyCharacteristic(gatt, preferredServiceUuid)
                writeCharacteristic = selectWriteCharacteristic(gatt, preferredServiceUuid)

                if (notifyChar == null) {
                    if (!completed) {
                        completed = true
                        mainHandler.post {
                            result.error("NO_SCALE_SERVICE", "No supported weighing scale service found.", null)
                        }
                    }
                    return
                }

                gatt.setCharacteristicNotification(notifyChar, true)
                val cccd = notifyChar.getDescriptor(UUID.fromString(CCCD_UUID))
                if (cccd != null) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        gatt.writeDescriptor(cccd, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                    } else {
                        @Suppress("DEPRECATION")
                        cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                        @Suppress("DEPRECATION")
                        gatt.writeDescriptor(cccd)
                    }
                }

                if (!completed) {
                    completed = true
                    mainHandler.post { result.success(null) }
                }
            }

            @Deprecated("Deprecated in Android 13")
            override fun onCharacteristicChanged(
                gatt: BluetoothGatt,
                characteristic: BluetoothGattCharacteristic,
            ) {
                @Suppress("DEPRECATION")
                val value = characteristic.value ?: return
                emitBleBytes(characteristic.uuid.toString(), value)
            }

            override fun onCharacteristicChanged(
                gatt: BluetoothGatt,
                characteristic: BluetoothGattCharacteristic,
                value: ByteArray,
            ) {
                emitBleBytes(characteristic.uuid.toString(), value)
            }
        }

        activeGatt = remoteDevice.connectGatt(
            activity,
            false,
            gattCallback,
            BluetoothDevice.TRANSPORT_LE,
        )
    }

    private fun selectNotifyCharacteristic(
        gatt: BluetoothGatt,
        preferredServiceUuid: String?,
    ): BluetoothGattCharacteristic? {
        val orderedServices = buildList {
            if (!preferredServiceUuid.isNullOrBlank()) add(preferredServiceUuid.lowercase())
            addAll(SUPPORTED_BLE_SERVICES)
        }.distinct()

        for (serviceUuid in orderedServices) {
            val service = gatt.getService(UUID.fromString(serviceUuid)) ?: continue
            val charUuid = when (serviceUuid) {
                WEIGHT_SCALE_SERVICE -> WEIGHT_MEASUREMENT_CHAR
                NORDIC_UART_SERVICE -> NORDIC_UART_TX_CHAR
                HM10_SERVICE -> HM10_CHAR
                else -> null
            }
            if (charUuid != null) {
                service.getCharacteristic(UUID.fromString(charUuid))?.let { return it }
            }
        }
        return null
    }

    private fun selectWriteCharacteristic(
        gatt: BluetoothGatt,
        preferredServiceUuid: String?,
    ): BluetoothGattCharacteristic? {
        val nus = gatt.getService(UUID.fromString(NORDIC_UART_SERVICE))
            ?.getCharacteristic(UUID.fromString(NORDIC_UART_RX_CHAR))
        if (nus != null && (preferredServiceUuid == null ||
                preferredServiceUuid.equals(NORDIC_UART_SERVICE, ignoreCase = true))
        ) {
            return nus
        }
        return gatt.getService(UUID.fromString(HM10_SERVICE))
            ?.getCharacteristic(UUID.fromString(HM10_CHAR))
    }

    @SuppressLint("MissingPermission")
    private fun writeBleCommand(bytes: ByteArray, result: MethodChannel.Result) {
        val gatt = activeGatt
        val char = writeCharacteristic
        if (gatt == null || char == null) {
            result.error("NOT_WRITABLE", "Scale does not expose a writable UART characteristic.", null)
            return
        }
        val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            gatt.writeCharacteristic(
                char,
                bytes,
                BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT,
            ) == BluetoothGatt.GATT_SUCCESS
        } else {
            @Suppress("DEPRECATION")
            char.value = bytes
            @Suppress("DEPRECATION")
            gatt.writeCharacteristic(char)
        }
        if (ok) result.success(null) else result.error("WRITE_FAILED", "BLE write failed.", null)
    }

    private fun emitBleBytes(charUuid: String, bytes: ByteArray) {
        mainHandler.post {
            bleEventSink?.success(
                mapOf(
                    "characteristicUuid" to charUuid,
                    "bytes" to bytes,
                ),
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun disconnectBleInternal(notify: Boolean) {
        val gatt = activeGatt
        activeGatt = null
        writeCharacteristic = null
        if (gatt != null) {
            runCatching {
                gatt.disconnect()
                gatt.close()
            }
        }
        if (notify) {
            mainHandler.post {
                bleEventSink?.success(mapOf("event" to "disconnected"))
            }
        }
    }

    private fun handleUsbMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "listDevices" -> result.success(listUsbDevices())
            "hasPermission" -> {
                val deviceId = call.argument<String>("deviceId")
                val device = findUsbDevice(deviceId)
                val mgr = activity.getSystemService(Context.USB_SERVICE) as? UsbManager
                result.success(device != null && mgr?.hasPermission(device) == true)
            }

            "requestPermission" -> requestUsbPermission(call.argument<String>("deviceId"), result)
            "open" -> {
                val deviceId = call.argument<String>("deviceId")
                val baudRate = call.argument<Int>("baudRate") ?: 9600
                val dataBits = call.argument<Int>("dataBits") ?: 8
                val stopBits = call.argument<Int>("stopBits") ?: 1
                val parity = call.argument<Int>("parity") ?: 0
                openUsbPort(deviceId, baudRate, dataBits, stopBits, parity, result)
            }

            "close" -> {
                closeUsbInternal(notifyDetached = false)
                result.success(null)
            }

            "writeBytes" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.error("INVALID_ARGS", "Missing bytes payload", null)
                } else {
                    writeUsbBytes(bytes, result)
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun registerUsbReceiver() {
        if (usbReceiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(ACTION_USB_PERMISSION)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(usbReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            activity.registerReceiver(usbReceiver, filter)
        }
        usbReceiverRegistered = true
    }

    private fun listUsbDevices(): List<Map<String, Any?>> {
        val mgr = activity.getSystemService(Context.USB_SERVICE) as? UsbManager ?: return emptyList()
        return mgr.deviceList.values.map { device ->
            mapOf(
                "deviceId" to device.deviceName,
                "vendorId" to device.vendorId,
                "productId" to device.productId,
                "productName" to (device.productName ?: "USB Serial Scale"),
            )
        }
    }

    private fun findUsbDevice(deviceId: String?): UsbDevice? {
        if (deviceId.isNullOrBlank()) return null
        val mgr = activity.getSystemService(Context.USB_SERVICE) as? UsbManager ?: return null
        return mgr.deviceList[deviceId] ?: mgr.deviceList.values.firstOrNull { it.deviceName == deviceId }
    }

    private fun requestUsbPermission(deviceId: String?, result: MethodChannel.Result) {
        val mgr = activity.getSystemService(Context.USB_SERVICE) as? UsbManager
        val device = findUsbDevice(deviceId)
        if (mgr == null || device == null) {
            result.success(false)
            return
        }
        if (mgr.hasPermission(device)) {
            result.success(true)
            return
        }
        pendingUsbPermResult = result
        pendingUsbPermDeviceName = device.deviceName
        val intent = Intent(ACTION_USB_PERMISSION).setPackage(activity.packageName)
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getBroadcast(activity, 0, intent, flags)
        mgr.requestPermission(device, pi)
    }

    private fun openUsbPort(
        deviceId: String?,
        baudRate: Int,
        dataBits: Int,
        stopBits: Int,
        parity: Int,
        result: MethodChannel.Result,
    ) {
        val mgr = activity.getSystemService(Context.USB_SERVICE) as? UsbManager
        val device = findUsbDevice(deviceId)
        if (mgr == null || device == null) {
            result.error("DEVICE_NOT_FOUND", "USB scale not connected.", null)
            return
        }
        if (!mgr.hasPermission(device)) {
            result.error("PERMISSION_DENIED", "USB permission required.", null)
            return
        }

        closeUsbInternal(notifyDetached = false)

        val iface = selectDataInterface(device)
        val connection = mgr.openDevice(device)
        if (iface == null || connection == null || !connection.claimInterface(iface, true)) {
            connection?.close()
            result.error("OPEN_FAILED", "Unable to claim USB serial interface.", null)
            return
        }

        var inEp: UsbEndpoint? = null
        var outEp: UsbEndpoint? = null
        for (i in 0 until iface.endpointCount) {
            val ep = iface.getEndpoint(i)
            if (ep.type == UsbConstants.USB_ENDPOINT_XFER_BULK) {
                if (ep.direction == UsbConstants.USB_DIR_IN && inEp == null) inEp = ep
                if (ep.direction == UsbConstants.USB_DIR_OUT && outEp == null) outEp = ep
            }
        }
        if (inEp == null) {
            connection.releaseInterface(iface)
            connection.close()
            result.error("NO_ENDPOINT", "No USB bulk IN endpoint available.", null)
            return
        }

        configureSerialLine(connection, device, baudRate, dataBits, stopBits, parity)

        usbConnection = connection
        usbInterface = iface
        usbInEndpoint = inEp
        usbOutEndpoint = outEp
        openedUsbDeviceName = device.deviceName
        startUsbReaderLoop(connection, inEp)
        result.success(null)
    }

    private fun selectDataInterface(device: UsbDevice): UsbInterface? {
        for (i in 0 until device.interfaceCount) {
            val iface = device.getInterface(i)
            if (iface.interfaceClass == UsbConstants.USB_CLASS_CDC_DATA ||
                iface.interfaceClass == UsbConstants.USB_CLASS_VENDOR_SPEC
            ) {
                return iface
            }
        }
        return if (device.interfaceCount > 0) device.getInterface(0) else null
    }

    private fun configureSerialLine(
        connection: UsbDeviceConnection,
        device: UsbDevice,
        baudRate: Int,
        dataBits: Int,
        stopBits: Int,
        parity: Int,
    ) {
        when (device.vendorId) {
            0x10C4 -> {
                // Silicon Labs CP210x enable UART + baud rate
                connection.controlTransfer(0x41, 0x00, 0x0001, 0, null, 0, 500)
                val baudLe = byteArrayOf(
                    (baudRate and 0xFF).toByte(),
                    ((baudRate shr 8) and 0xFF).toByte(),
                    ((baudRate shr 16) and 0xFF).toByte(),
                    ((baudRate shr 24) and 0xFF).toByte(),
                )
                connection.controlTransfer(0x41, 0x1E, 0, 0, baudLe, baudLe.size, 500)
            }

            0x1A86 -> {
                // WCH CH340 basic initialization at 9600/configured baud
                connection.controlTransfer(0x40, 0xA1, 0, 0, null, 0, 500)
                connection.controlTransfer(0x40, 0xA4, 0x009F.inv() and 0xFFFF, 0, null, 0, 500)
            }

            else -> {
                // Standard USB CDC-ACM SET_LINE_CODING (0x20) & SET_CONTROL_LINE_STATE (0x22)
                val coding = byteArrayOf(
                    (baudRate and 0xFF).toByte(),
                    ((baudRate shr 8) and 0xFF).toByte(),
                    ((baudRate shr 16) and 0xFF).toByte(),
                    ((baudRate shr 24) and 0xFF).toByte(),
                    when (stopBits) {
                        2 -> 2
                        else -> 0
                    }.toByte(),
                    parity.toByte(),
                    dataBits.toByte(),
                )
                connection.controlTransfer(0x21, 0x20, 0, 0, coding, coding.size, 500)
                connection.controlTransfer(0x21, 0x22, 0x03, 0, null, 0, 500)
            }
        }
    }

    private fun startUsbReaderLoop(connection: UsbDeviceConnection, inEndpoint: UsbEndpoint) {
        usbReading.set(true)
        val buffer = ByteArray(inEndpoint.maxPacketSize.coerceAtLeast(64))
        val thread = Thread {
            while (usbReading.get()) {
                val read = connection.bulkTransfer(inEndpoint, buffer, buffer.size, 250)
                if (read > 0) {
                    val copy = buffer.copyOf(read)
                    mainHandler.post {
                        usbEventSink?.success(mapOf("bytes" to copy))
                    }
                }
            }
        }
        thread.name = "billbench-usb-scale-reader"
        thread.isDaemon = true
        usbReadThread = thread
        thread.start()
    }

    private fun writeUsbBytes(bytes: ByteArray, result: MethodChannel.Result) {
        val conn = usbConnection
        val outEp = usbOutEndpoint
        if (conn == null || outEp == null) {
            result.error("NOT_WRITABLE", "USB serial port has no writable endpoint.", null)
            return
        }
        val sent = conn.bulkTransfer(outEp, bytes, bytes.size, 500)
        if (sent >= 0) result.success(null) else result.error("WRITE_FAILED", "USB write failed.", null)
    }

    private fun closeUsbInternal(notifyDetached: Boolean) {
        usbReading.set(false)
        usbReadThread?.interrupt()
        usbReadThread = null
        val conn = usbConnection
        val iface = usbInterface
        usbConnection = null
        usbInterface = null
        usbInEndpoint = null
        usbOutEndpoint = null
        openedUsbDeviceName = null
        if (conn != null) {
            runCatching {
                if (iface != null) conn.releaseInterface(iface)
                conn.close()
            }
        }
        if (notifyDetached) {
            mainHandler.post {
                usbEventSink?.success(mapOf("event" to "detached"))
            }
        }
    }

    companion object {
        private const val REQUEST_BLE_PERMS = 4108
        private const val ACTION_USB_PERMISSION = "io.github.erebash.billbench.USB_SCALE_PERMISSION"

        private const val WEIGHT_SCALE_SERVICE = "0000181d-0000-1000-8000-00805f9b34fb"
        private const val WEIGHT_MEASUREMENT_CHAR = "00002a9d-0000-1000-8000-00805f9b34fb"
        private const val NORDIC_UART_SERVICE = "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
        private const val NORDIC_UART_RX_CHAR = "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
        private const val NORDIC_UART_TX_CHAR = "6e400003-b5a3-f393-e0a9-e50e24dcca9e"
        private const val HM10_SERVICE = "0000ffe0-0000-1000-8000-00805f9b34fb"
        private const val HM10_CHAR = "0000ffe1-0000-1000-8000-00805f9b34fb"
        private const val CCCD_UUID = "00002902-0000-1000-8000-00805f9b34fb"

        private val SUPPORTED_BLE_SERVICES = setOf(
            WEIGHT_SCALE_SERVICE,
            NORDIC_UART_SERVICE,
            HM10_SERVICE,
        )
    }
}
