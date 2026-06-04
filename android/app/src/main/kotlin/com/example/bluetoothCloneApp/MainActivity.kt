package com.example.bluetoothCloneApp

import android.bluetooth.*
import android.bluetooth.le.*
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.*

/**
 * MainActivity handles the native BLE integration for Android.
 * It implements Scanning, GATT Client (Service Discovery), and GATT Server (Peripheral Mode/Cloning).
 * 
 * Architectural Choice:
 * - MethodChannel: For imperative commands (startScan, connect, startCloning).
 * - EventChannel: For reactive streams (Scan results, BT State, Connection status).
 */
class MainActivity : FlutterActivity() {
    private val TAG = "BLE_CLONE_NATIVE"
    
    // Channel Identifiers
    private val METHOD_CHANNEL = "com.example.bluetoothCloneApp/ble_methods"
    private val SCAN_EVENT_CHANNEL = "com.example.bluetoothCloneApp/ble_scan"
    private val STATE_EVENT_CHANNEL = "com.example.bluetoothCloneApp/ble_state"
    private val CONNECTION_EVENT_CHANNEL = "com.example.bluetoothCloneApp/ble_connection"

    private var bluetoothManager: BluetoothManager? = null
    private var scanEventSink: EventChannel.EventSink? = null
    private var stateEventSink: EventChannel.EventSink? = null
    private var connectionEventSink: EventChannel.EventSink? = null
    
    private val discoveredDevices = mutableSetOf<String>()
    private var bluetoothLeScanner: BluetoothLeScanner? = null
    private var bluetoothLeAdvertiser: BluetoothLeAdvertiser? = null
    private var gattServer: BluetoothGattServer? = null
    private var activeGatt: BluetoothGatt? = null
    private var discoveryResult: MethodChannel.Result? = null

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        bluetoothManager = getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // Setup Method Channel for commands
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            val adapter = bluetoothManager?.adapter
            when (call.method) {
                "isBluetoothEnabled" -> result.success(adapter?.isEnabled == true)
                "requestBluetoothEnable" -> {
                    if (adapter?.isEnabled == false) {
                        val intent = Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)
                        startActivity(intent)
                    }
                    result.success(true)
                }
                "getBondedDevices" -> {
                    val bonded = adapter?.bondedDevices?.map { device: BluetoothDevice ->
                        mapOf(
                            "id" to device.address,
                            "name" to (device.name ?: "Unknown"),
                            "rssi" to -100,
                            "isConnected" to false
                        )
                    } ?: listOf<Map<String, Any>>()
                    result.success(bonded)
                }
                "startScan" -> {
                    if (adapter?.isEnabled == true) {
                        bluetoothLeScanner = adapter.bluetoothLeScanner
                        startScan()
                        result.success(null)
                    } else {
                        result.error("BT_OFF", "Bluetooth is off", null)
                    }
                }
                "stopScan" -> {
                    stopScan()
                    result.success(null)
                }
                "connectToDevice" -> {
                    val id = call.argument<String>("deviceId")
                    if (id != null) connectToDevice(id, result)
                    else result.error("ARG_ERR", "ID null", null)
                }
                "disconnectDevice" -> {
                    disconnectDevice()
                    result.success(null)
                }
                "discoverServices" -> {
                    val id = call.argument<String>("deviceId")
                    if (id != null) discoverServices(id, result) 
                    else result.error("ARG_ERR", "ID null", null)
                }
                "startCloning" -> {
                    val services = call.argument<List<Map<String, Any>>>("services")
                    if (services != null) result.success(startCloning(services))
                    else result.error("ARG_ERR", "Services null", null)
                }
                "stopCloning" -> {
                    stopCloning()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Setup Event Channels for streams
        EventChannel(messenger, SCAN_EVENT_CHANNEL).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, events: EventChannel.EventSink?) { scanEventSink = events }
            override fun onCancel(args: Any?) { scanEventSink = null }
        })

        EventChannel(messenger, STATE_EVENT_CHANNEL).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, events: EventChannel.EventSink?) {
                stateEventSink = events
                stateEventSink?.success(bluetoothManager?.adapter?.isEnabled == true)
            }
            override fun onCancel(args: Any?) { stateEventSink = null }
        })

        EventChannel(messenger, CONNECTION_EVENT_CHANNEL).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, events: EventChannel.EventSink?) { connectionEventSink = events }
            override fun onCancel(args: Any?) { connectionEventSink = null }
        })

        // Receiver for Bluetooth State Changes
        val filter = IntentFilter()
        filter.addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
        filter.addAction(BluetoothDevice.ACTION_FOUND)
        filter.addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
        
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(bluetoothReceiver, filter, Context.RECEIVER_EXPORTED)
        else registerReceiver(bluetoothReceiver, filter)
    }

    private val bluetoothReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val action = intent?.action
            if (action == BluetoothAdapter.ACTION_STATE_CHANGED) {
                val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
                runOnUiThread { stateEventSink?.success(state == BluetoothAdapter.STATE_ON) }
            } else if (action == BluetoothDevice.ACTION_FOUND) {
                // Handle Classic Bluetooth discovery results
                val device = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)
                device?.let {
                    if (it.address !in discoveredDevices) {
                        discoveredDevices.add(it.address)
                        val map = mapOf(
                            "id" to it.address,
                            "name" to (it.name ?: "Unknown"),
                            "rssi" to intent.getShortExtra(BluetoothDevice.EXTRA_RSSI, -100).toInt(),
                            "isConnected" to false
                        )
                        runOnUiThread { scanEventSink?.success(map) }
                    }
                }
            } else if (action == BluetoothDevice.ACTION_BOND_STATE_CHANGED) {
                val bondState = intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.ERROR)
                val device = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)
                // If bonding completes while we are trying to discover services, trigger discovery
                if (bondState == BluetoothDevice.BOND_BONDED && activeGatt?.device?.address == device?.address) {
                    mainHandler.postDelayed({ activeGatt?.discoverServices() }, 1000)
                }
            }
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            Log.d(TAG, "onConnectionStateChange: status=$status, newState=$newState")
            
            if (status != BluetoothGatt.GATT_SUCCESS) {
                Log.e(TAG, "GATT Error: $status")
                gatt.close()
                if (activeGatt?.device?.address == gatt.device.address) {
                    activeGatt = null
                }
                runOnUiThread { connectionEventSink?.success("disconnected") }
                return
            }

            val stateString = when (newState) {
                BluetoothProfile.STATE_CONNECTED -> "connected"
                BluetoothProfile.STATE_DISCONNECTED -> "disconnected"
                BluetoothProfile.STATE_CONNECTING -> "connecting"
                else -> "disconnected"
            }
            runOnUiThread { connectionEventSink?.success(stateString) }
            
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                // Trigger service discovery after a short delay for stability
                mainHandler.postDelayed({
                    if (gatt.device.bondState != BluetoothDevice.BOND_BONDING) {
                        gatt.discoverServices()
                    }
                }, 1000)
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                gatt.close()
                if (activeGatt?.device?.address == gatt.device.address) {
                    activeGatt = null
                }
            }
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS && discoveryResult != null) {
                val services = gatt.services.map { s: BluetoothGattService ->
                    mapOf(
                        "uuid" to s.uuid.toString(),
                        "characteristics" to s.characteristics.map { c: BluetoothGattCharacteristic ->
                            mapOf(
                                "uuid" to c.uuid.toString(),
                                "properties" to getProps(c.properties),
                                "permissions" to getPerms(c.permissions)
                            )
                        }
                    )
                }
                runOnUiThread {
                    discoveryResult?.success(services)
                    discoveryResult = null
                }
            }
        }
    }

    private fun connectToDevice(deviceId: String, result: MethodChannel.Result) {
        val adapter = bluetoothManager?.adapter
        val device = adapter?.getRemoteDevice(deviceId) ?: run {
            result.error("DEV_ERR", "Device not found", null)
            return
        }

        activeGatt?.close()
        activeGatt = null

        // Connect using TRANSPORT_AUTO to support both LE and Classic
        mainHandler.postDelayed({
            activeGatt = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                device.connectGatt(this, false, gattCallback, BluetoothDevice.TRANSPORT_AUTO)
            } else {
                device.connectGatt(this, false, gattCallback)
            }
            result.success(true)
        }, 200)
    }

    private fun disconnectDevice() {
        activeGatt?.disconnect()
        activeGatt?.close()
        activeGatt = null
    }

    private fun discoverServices(deviceId: String, result: MethodChannel.Result) {
        val adapter = bluetoothManager?.adapter
        val device = adapter?.getRemoteDevice(deviceId)
        
        discoveryResult = result
        
        if (activeGatt != null && activeGatt?.device?.address == deviceId) {
            if (!activeGatt!!.discoverServices()) {
                result.error("DISC_ERR", "Failed to start service discovery", null)
                discoveryResult = null
            }
        } else {
            // If not connected, we must connect first, then discover
            activeGatt?.close()
            activeGatt = device?.connectGatt(this, false, gattCallback)
            // The result will be sent in onServicesDiscovered
        }
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val device = result.device
            if (device.address !in discoveredDevices) {
                discoveredDevices.add(device.address)
                val map = mapOf(
                    "id" to device.address,
                    "name" to (result.scanRecord?.deviceName ?: device.name ?: "Unknown"),
                    "rssi" to result.rssi,
                    "isConnected" to false
                )
                runOnUiThread { scanEventSink?.success(map) }
            }
        }
    }

    private fun startScan() {
        discoveredDevices.clear()
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        bluetoothLeScanner?.startScan(null, settings, scanCallback)
        bluetoothManager?.adapter?.startDiscovery() // Also start classic discovery
    }

    private fun stopScan() {
        bluetoothLeScanner?.stopScan(scanCallback)
        bluetoothManager?.adapter?.cancelDiscovery()
    }

    private fun getProps(p: Int): List<String> {
        val l = mutableListOf<String>()
        if (p and BluetoothGattCharacteristic.PROPERTY_READ != 0) l.add("read")
        if (p and BluetoothGattCharacteristic.PROPERTY_WRITE != 0) l.add("write")
        if (p and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE != 0) l.add("write_no_response")
        if (p and BluetoothGattCharacteristic.PROPERTY_NOTIFY != 0) l.add("notify")
        if (p and BluetoothGattCharacteristic.PROPERTY_INDICATE != 0) l.add("indicate")
        return l
    }

    private fun getPerms(p: Int): List<String> {
        val l = mutableListOf<String>()
        if (p and BluetoothGattCharacteristic.PERMISSION_READ != 0) l.add("read")
        if (p and BluetoothGattCharacteristic.PERMISSION_WRITE != 0) l.add("write")
        return l
    }

    private fun startCloning(services: List<Map<String, Any>>): Boolean {
        val adapter = bluetoothManager?.adapter ?: return false
        bluetoothLeAdvertiser = adapter.bluetoothLeAdvertiser ?: return false
        
        gattServer?.close()
        gattServer = bluetoothManager?.openGattServer(this, object : BluetoothGattServerCallback() {
            // Minimal implementation: In a real scenario, we'd handle read/write requests here.
        }) ?: return false
        
        services.forEach { sMap ->
            val s = BluetoothGattService(UUID.fromString(sMap["uuid"] as String), BluetoothGattService.SERVICE_TYPE_PRIMARY)
            (sMap["characteristics"] as List<Map<String, Any>>).forEach { cMap ->
                val props = cMap["properties"] as List<String>
                var pr = 0
                var pe = 0
                if ("read" in props) { 
                    pr = pr or BluetoothGattCharacteristic.PROPERTY_READ
                    pe = pe or BluetoothGattCharacteristic.PERMISSION_READ
                }
                if ("write" in props) { 
                    pr = pr or BluetoothGattCharacteristic.PROPERTY_WRITE
                    pe = pe or BluetoothGattCharacteristic.PERMISSION_WRITE
                }
                if ("write_no_response" in props) pr = pr or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE
                if ("notify" in props) pr = pr or BluetoothGattCharacteristic.PROPERTY_NOTIFY
                if ("indicate" in props) pr = pr or BluetoothGattCharacteristic.PROPERTY_INDICATE
                
                s.addCharacteristic(BluetoothGattCharacteristic(UUID.fromString(cMap["uuid"] as String), pr, pe))
            }
            gattServer?.addService(s)
        }

        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setConnectable(true)
            .build()
        val data = AdvertiseData.Builder().setIncludeDeviceName(true).build()
        
        bluetoothLeAdvertiser?.startAdvertising(settings, data, object : AdvertiseCallback() {
            override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                Log.d(TAG, "Advertising started successfully")
            }
        })
        return true
    }

    private fun stopCloning() {
        bluetoothLeAdvertiser?.stopAdvertising(object : AdvertiseCallback() {})
        gattServer?.close()
        gattServer = null
    }

    override fun onDestroy() {
        super.onDestroy()
        unregisterReceiver(bluetoothReceiver)
    }
}
