import 'package:flutter/material.dart';
import '../../models/ble_models.dart';
import '../../services/ble_service.dart';

class DeviceDetailScreen extends StatefulWidget {
  final BleDevice device;

  const DeviceDetailScreen({super.key, required this.device});

  @override
  State<DeviceDetailScreen> createState() => _DeviceDetailScreenState();
}

class _DeviceDetailScreenState extends State<DeviceDetailScreen> {
  final NativeBleService _bleService = NativeBleService();
  List<BleService>? _services;
  bool _isLoading = true;
  bool _isCloning = false;
  String _connectionStatus = 'connected';

  @override
  void initState() {
    super.initState();
    _listenToConnection();
    _loadServices();
  }

  void _listenToConnection() {
    _bleService.connectionStream.listen((status) {
      if (mounted) {
        setState(() => _connectionStatus = status);
        if (status == 'disconnected') {
          // If disconnected while viewing details, we can't do much
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Device disconnected.')),
          );
        }
      }
    });
  }

  Future<void> _loadServices() async {
    setState(() => _isLoading = true);
    try {
      final services = await _bleService.discoverServices(widget.device.id);
      if (mounted) {
        setState(() {
          _services = services;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load services: $e')),
        );
      }
    }
  }

  Future<void> _cloneProfile() async {
    if (_services == null || _services!.isEmpty) return;
    
    setState(() => _isCloning = true);
    try {
      final success = await _bleService.startCloning(_services!);
      if (mounted) {
        _showCloneStatusDialog(success);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isCloning = false);
    }
  }

  void _showCloneStatusDialog(bool success) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(success ? 'Cloning Active' : 'Cloning Failed'),
        content: Text(success 
          ? 'Your phone is now broadcasting the GATT profile of ${widget.device.name}.'
          : 'Failed to initialize peripheral mode.'),
        actions: [
          TextButton(
            onPressed: () {
              if (success) _bleService.stopCloning();
              Navigator.pop(context);
            },
            child: Text(success ? 'Stop Cloning' : 'Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      appBar: AppBar(
        title: Column(
          children: [
            Text(widget.device.name ?? 'Device Info', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            Text(
              _connectionStatus.toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                color: _connectionStatus == 'connected' ? Colors.green : theme.colorScheme.error,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _buildDeviceInfoCard(theme),
                Expanded(
                  child: _services == null || _services!.isEmpty
                      ? const Center(child: Text('No services found.'))
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _services!.length,
                          itemBuilder: (context, index) {
                            final service = _services![index];
                            return _buildServiceTile(service, theme);
                          },
                        ),
                ),
                _buildCloneButton(theme),
              ],
            ),
    );
  }

  Widget _buildDeviceInfoCard(ThemeData theme) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceVariant.withOpacity(0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('MAC ADDRESS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey)),
          Text(widget.device.id, style: const TextStyle(fontSize: 14, fontFamily: 'monospace')),
        ],
      ),
    );
  }

  Widget _buildServiceTile(BleService service, ThemeData theme) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text(
          'Service: ${service.uuid.substring(0, 8)}...',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        subtitle: Text(service.uuid, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        children: service.characteristics.map((char) {
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            title: Text('Char: ${char.uuid.substring(0, 8)}...', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            subtitle: Wrap(
              spacing: 4,
              children: char.properties.map((p) => _buildPropertyChip(p, theme)).toList(),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPropertyChip(String property, ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        property.toUpperCase(),
        style: TextStyle(fontSize: 9, color: theme.colorScheme.onSecondaryContainer, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildCloneButton(ThemeData theme) {
    final bool canClone = _services != null && _services!.isNotEmpty && _connectionStatus == 'connected';
    
    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: ElevatedButton(
        onPressed: _isCloning || !canClone ? null : _cloneProfile,
        style: ElevatedButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          backgroundColor: theme.colorScheme.primary,
          foregroundColor: theme.colorScheme.onPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 2,
        ),
        child: _isCloning
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
            : const Text('CLONE TO PERIPHERAL', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1)),
      ),
    );
  }
}
