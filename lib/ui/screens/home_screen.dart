import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../models/ble_models.dart';
import '../../services/ble_service.dart';
import 'device_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final NativeBleService _bleService = NativeBleService();
  final List<BleDevice> _scannedDevices = [];
  List<BleDevice> _pairedDevices = [];
  bool _isScanning = false;
  bool _isBluetoothOn = false;
  int _permissionDeniedCount = 0;
  String _connectionStatus = 'disconnected';
  String? _connectedDeviceId;

  @override
  void initState() {
    super.initState();
    _listenToChannels();
    _checkInitialState();
  }

  void _listenToChannels() {
    // Listen for Bluetooth Adapter state changes (ON/OFF)
    _bleService.stateStream.listen((isEnabled) {
      if (mounted) {
        setState(() {
          _isBluetoothOn = isEnabled;
          if (!isEnabled) _isScanning = false;
        });
        if (isEnabled) _fetchPairedDevices();
      }
    });

    // Listen for connection status changes
    _bleService.connectionStream.listen((status) {
      if (mounted) {
        setState(() => _connectionStatus = status);
        if (status == 'disconnected') {
          setState(() => _connectedDeviceId = null);
        }
      }
    });
  }

  Future<void> _checkInitialState() async {
    await _requestPermissions();
    try {
      final isOn = await _bleService.isBluetoothEnabled();
      if (mounted) {
        setState(() => _isBluetoothOn = isOn);
        if (isOn) _fetchPairedDevices();
      }
    } catch (e) {
      debugPrint('Error checking BT status: $e');
    }
  }

  Future<void> _fetchPairedDevices() async {
    try {
      final devices = await _bleService.getBondedDevices();
      if (mounted) setState(() => _pairedDevices = devices);
    } catch (e) {
      debugPrint('Error fetching paired devices: $e');
    }
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.bluetoothAdvertise,
      Permission.location,
    ].request();
  }

  Future<bool> _handlePermissions() async {
    final status = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.bluetoothAdvertise,
      Permission.location,
    ].request();

    bool allGranted = status.values.every((s) => s.isGranted);
    
    if (!mounted) return false;

    if (allGranted) {
      _permissionDeniedCount = 0;
      return true;
    }

    _permissionDeniedCount++;
    
    bool permanentlyDenied = status.values.any((s) => s.isPermanentlyDenied);

    if (_permissionDeniedCount >= 3 || permanentlyDenied) {
      _showPermissionSettingsDialog();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Permissions required to scan. Denied $_permissionDeniedCount/3 times.'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    return false;
  }

  void _showPermissionSettingsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permissions Required'),
        content: const Text(
          'Bluetooth and Location permissions are required to discover nearby devices. '
          'Please enable them in settings.'
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              openAppSettings();
              Navigator.pop(context);
            },
            child: const Text('Settings'),
          ),
        ],
      ),
    );
  }

  void _toggleScan() async {
    if (!_isBluetoothOn) {
      _showBluetoothOffDialog();
      return;
    }

    if (!_isScanning) {
      bool permissionsGranted = await _handlePermissions();
      if (!permissionsGranted) return;
    }

    if (_isScanning) {
      await _bleService.stopScan();
      setState(() => _isScanning = false);
    } else {
      setState(() {
        _scannedDevices.clear();
        _isScanning = true;
      });
      await _bleService.startScan();
      _bleService.scanResults.listen((device) {
        if (!mounted) return;
        setState(() {
          final index = _scannedDevices.indexWhere((d) => d.id == device.id);
          if (index == -1) {
            _scannedDevices.insert(0, device);
          } else {
            _scannedDevices[index] = device;
          }
        });
      });
    }
  }

  void _handleConnect(BleDevice device) async {
    if (_connectedDeviceId != null && _connectedDeviceId != device.id) {
      await _bleService.disconnectDevice();
    }
    
    setState(() {
      _connectedDeviceId = device.id;
      _connectionStatus = 'connecting';
    });
    
    try {
      await _bleService.connectToDevice(device.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Connection failed: $e')),
        );
      }
    }
  }

  void _navigateToClone(BleDevice device) {
    if (_connectedDeviceId != device.id || _connectionStatus != 'connected') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please connect to the device first.')),
      );
      return;
    }
    
    _bleService.stopScan();
    setState(() => _isScanning = false);
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => DeviceDetailScreen(device: device)),
    );
  }

  void _showBluetoothOffDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bluetooth is Off'),
        content: const Text('Please enable Bluetooth to start scanning.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              _bleService.requestBluetoothEnable();
              Navigator.pop(context);
            },
            child: const Text('Turn On'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('BLE Clone', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(_isScanning ? Icons.stop_circle : Icons.search_rounded),
            color: _isScanning
                ? theme.colorScheme.error
                : (_isBluetoothOn ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant),
            iconSize: 28,
            onPressed: _toggleScan,
          )
        ],
      ),
      body: Column(
        children: [
          if (!_isBluetoothOn)
            Container(
              width: double.infinity,
              color: theme.colorScheme.errorContainer,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
              child: Text(
                'Bluetooth is disabled',
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.onErrorContainer, fontWeight: FontWeight.w600),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                _buildSectionHeader(context, 'DISCOVERED DEVICES', _isScanning),
                if (_scannedDevices.isEmpty && !_isScanning)
                  _buildEmptyState(context, 'No devices discovered yet.\nTap search to begin.')
                else if (_scannedDevices.isEmpty && _isScanning)
                  const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
                else
                  ..._scannedDevices.map((d) => _buildDeviceCard(context, d)),
                
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Divider(),
                ),
                
                _buildSectionHeader(context, 'PAIRED DEVICES', false),
                if (_pairedDevices.isEmpty)
                  _buildEmptyState(context, 'No paired devices found.')
                else
                  ..._pairedDevices.map((d) => _buildDeviceCard(context, d)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title, bool isScanning) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary.withOpacity(0.8),
              letterSpacing: 1.2,
            ),
          ),
          if (isScanning)
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, String message) {
    return Padding(
      padding: const EdgeInsets.all(40.0),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 14),
      ),
    );
  }

  Widget _buildDeviceCard(BuildContext context, BleDevice device) {
    final theme = Theme.of(context);
    final isConnected = _connectedDeviceId == device.id && _connectionStatus == 'connected';
    final isConnecting = _connectedDeviceId == device.id && _connectionStatus == 'connecting';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _handleConnect(device),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            children: [
              _buildDeviceIcon(context, isConnected, isConnecting),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name ?? 'Unknown Device',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isConnected ? 'CONNECTED' : (isConnecting ? 'CONNECTING...' : device.id),
                      style: TextStyle(
                        fontSize: 12,
                        color: isConnected ? Colors.green : theme.colorScheme.onSurfaceVariant,
                        fontWeight: isConnected ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
              if (isConnected)
                ElevatedButton(
                  onPressed: () => _navigateToClone(device),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    minimumSize: const Size(0, 36),
                  ),
                  child: const Text('Clone', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                )
              else
                IconButton(
                  icon: const Icon(Icons.arrow_forward_ios_rounded, size: 18),
                  onPressed: () => _navigateToClone(device),
                  color: theme.colorScheme.onSurfaceVariant.withOpacity(0.5),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceIcon(BuildContext context, bool isConnected, bool isConnecting) {
    final theme = Theme.of(context);
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: isConnected ? Colors.green.withOpacity(0.1) : theme.colorScheme.primaryContainer.withOpacity(0.4),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: isConnecting
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(
                isConnected ? Icons.bluetooth_connected_rounded : Icons.bluetooth_rounded,
                color: isConnected ? Colors.green : theme.colorScheme.primary,
              ),
      ),
    );
  }
}
