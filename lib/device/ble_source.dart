import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'cyclops_parser.dart';
import 'temperature_source.dart';

/// Generic BLE source: scans, connects (and auto-reconnects), subscribes to
/// EVERY notify/indicate characteristic and logs the GATT table. The parser
/// decides which packets are temperatures (see CyclopsParser).
class BleSource extends TemperatureSource {
  final ValueNotifier<String?> lastDeviceId = ValueNotifier(null);

  BluetoothDevice? _dev;
  bool _want = false; // user wants to stay connected -> retry on drop
  Timer? _retry;
  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  final List<StreamSubscription<List<int>>> _charSubs = [];

  @override
  Future<void> startScan() async {
    if (!await FlutterBluePlus.isSupported) {
      addLog('BLE is not supported on this phone');
      return;
    }
    if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
      try {
        await FlutterBluePlus.turnOn();
      } catch (e) {
        addLog('Please turn Bluetooth on ($e)');
        return;
      }
    }

    final found = <String, FoundDevice>{};
    devices.value = const [];
    await _scanSub?.cancel();
    _scanSub = FlutterBluePlus.onScanResults.listen(
      (results) {
        for (final r in results) {
          final name = r.device.platformName.isNotEmpty
              ? r.device.platformName
              : r.advertisementData.advName;
          if (name.isEmpty) continue;
          found[r.device.remoteId.str] =
              FoundDevice(name: name, id: r.device.remoteId.str, device: r.device);
        }
        devices.value = found.values.toList();
      },
      onError: (Object e) => addLog('scan error: $e'),
    );

    state.value = ConnState.scanning;
    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 15));
      await FlutterBluePlus.isScanning.where((s) => s == false).first;
    } catch (e) {
      addLog('scan failed: $e');
    }
    if (state.value == ConnState.scanning) state.value = ConnState.disconnected;
  }

  @override
  Future<void> connect(FoundDevice d) async {
    final dev = d.device;
    if (dev == null) return;
    _want = true;
    await FlutterBluePlus.stopScan();
    await _connectDevice(dev);
  }

  /// Reconnect to the device used last time (no scan needed).
  Future<void> autoConnectLast() async {
    final id = lastDeviceId.value;
    if (id == null) return;
    _want = true;
    await _connectDevice(BluetoothDevice.fromId(id));
  }

  Future<void> _connectDevice(BluetoothDevice dev) async {
    _retry?.cancel();
    if (state.value == ConnState.connected || state.value == ConnState.connecting) {
      return;
    }
    state.value = ConnState.connecting;
    try {
      await dev.connect(license: License.free, timeout: const Duration(seconds: 15));
    } catch (e) {
      addLog('connect failed: $e');
      state.value = ConnState.disconnected;
      _scheduleRetry(dev);
      return;
    }
    _dev = dev;
    lastDeviceId.value = dev.remoteId.str;
    addLog('connected to ${dev.remoteId.str}');

    await _connSub?.cancel();
    _connSub = dev.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected) {
        addLog('disconnected');
        _cleanup();
        state.value = ConnState.disconnected;
        _scheduleRetry(dev);
      }
    });

    try {
      final services = await dev.discoverServices();
      for (final s in services) {
        addLog('service ${s.uuid}');
        for (final c in s.characteristics) {
          final p = c.properties;
          addLog('  char ${c.uuid} [${_props(p)}]');
          if (p.notify || p.indicate) {
            try {
              await c.setNotifyValue(true);
              _charSubs.add(
                  c.onValueReceived.listen((v) => _onData(c.uuid.toString(), v)));
            } catch (e) {
              addLog('  subscribe failed: $e');
            }
          }
        }
      }
      state.value = ConnState.connected;
    } catch (e) {
      addLog('service discovery failed: $e');
      try {
        await dev.disconnect(); // listener above schedules the retry
      } catch (_) {}
    }
  }

  void _scheduleRetry(BluetoothDevice dev) {
    if (!_want) return;
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 3), () => _connectDevice(dev));
  }

  void _onData(String uuid, List<int> bytes) {
    emitRaw(RawPacket(uuid, bytes));
    final v = CyclopsParser.parse(uuid, bytes);
    if (v != null) emitReading(v);
  }

  String _props(CharacteristicProperties p) => [
        if (p.read) 'read',
        if (p.write) 'write',
        if (p.writeWithoutResponse) 'writeNoResp',
        if (p.notify) 'notify',
        if (p.indicate) 'indicate',
      ].join(',');

  void _cleanup() {
    for (final s in _charSubs) {
      s.cancel();
    }
    _charSubs.clear();
    _connSub?.cancel();
    _connSub = null;
  }

  @override
  Future<void> disconnect() async {
    _want = false;
    _retry?.cancel();
    final d = _dev;
    _cleanup();
    _dev = null;
    try {
      await d?.disconnect();
    } catch (_) {}
    state.value = ConnState.disconnected;
  }
}
