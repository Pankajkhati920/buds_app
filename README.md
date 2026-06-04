# BLE Clone Application

A high-performance Flutter application built to discover BLE devices, read their GATT profile structures, and "clone" them by initializing the mobile device as a BLE Peripheral.

## Core Features
- **Dual-Mode Scanning**: Combines LE Scanning and Classic Discovery to find all nearby devices (Buds, Speakers, etc.).
- **GATT Profile Discovery**: Connects to a target device and extracts its full Service and Characteristic hierarchy.
- **Peripheral Cloning**: Turns the phone into a BLE Peripheral broadcasting the discovered GATT profile.
- **Native Implementation**: Built using Kotlin (`BluetoothGatt`) without external BLE plugins, ensuring full control and compliance.
- **Modern UI**: Clean Material 3 design with full support for Light and Dark modes.

## Setup and Run
1. **Prerequisites**:
   - Flutter SDK (^3.12.0)
   - Android Studio / VS Code
   - A physical Android device (BLE functionality is not available on emulators).
2. **Installation**:
   ```bash
   flutter pub get
   ```
3. **Execution**:
   ```bash
   flutter run
   ```

## Architectural Choices
### Flutter Layer (Presentation)
- **Separation of Concerns**: The UI is purely declarative. All business logic is encapsulated in `NativeBleService`.
- **Reactive Design**: Uses `Stream` and `EventChannel` to update the UI in real-time based on hardware events (BT state, scan results).
- **Theming**: Implements a custom `ThemeData` seed for consistent professional looks across system themes.

### Native Layer (Core Logic)
- **MethodChannel**: Used for imperative requests (e.g., `startScan`, `connectToDevice`).
- **EventChannel**: Used for high-frequency or long-running data streams (e.g., scan results, connection status).
- **Lifecycle Management**: Properly handles Bluetooth Adapter states, Bonding (Pairing) events, and runtime permissions.

## Data Mapping (MethodChannel)
GATT Profiles are mapped between Native and Dart using simple `Map<String, dynamic>` structures:
- **Service**: `{"uuid": "...", "characteristics": [...]}`
- **Characteristic**: `{"uuid": "...", "properties": ["read", "write", ...], "permissions": [...]}`

## Platform-Specific Implementation Details
- **Bonding (Pairing)**: Added specific handling for `ACTION_BOND_STATE_CHANGED`. High-security devices (like Buds) often require pairing before service discovery can succeed.
- **Transport Selection**: Uses `TRANSPORT_AUTO` on supported versions to bridge the gap between Classic and LE hardware.
- **GATT Server Limits**: On Android, adding many services/characteristics to a local GATT server can be resource-intensive; this implementation adds them sequentially for stability.

## Limitations
- **Characteristic Value Caching**: This version clones the structure (UUIDs/Properties) but does not persistently mirror the real-time *values* of every characteristic.
- **iOS Support**: Native implementation is provided for Android only (Kotlin).
