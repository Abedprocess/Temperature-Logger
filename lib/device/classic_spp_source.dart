import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_classic/flutter_blue_classic.dart';
import 'package:permission_handler/permission_handler.dart';

import 'cyclops_parser.dart';
import 'temperature_source.dart';

/// Bluetooth Classic (SPP) برای Cyclops L.
class ClassicSppSource extends TemperatureSource {
  /// هم‌نام با BleSource تا بقیه برنامه یکسان کار کند
  final ValueNotifier<String?> lastDeviceId = ValueNotifier(null);

  final FlutterBlueClassic _bt = FlutterBlueClassic(usesFineLocation: true);
  BluetoothConnection? _conn;
  StreamSubscription<Uint8List>? _inSub;
  StreamSubscription<BluetoothDevice>? _scanSub;
  final StringBuffer _buf = StringBuffer();
  bool _want = false;
  Timer? _retry;
  Timer? _release;
  double? _lastLive;
  String? _address;

  // ---- اسکن ---------------------------------------------------------------

  @override
  Future<void> startScan() async {
    final perms = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
    if (perms[Permission.bluetoothConnect]?.isGranted != true) {
      addLog('مجوز Bluetooth داده نشد');
      return;
    }

    state.value = ConnState.scanning;
    devices.value = const [];
    final found = <String, FoundDevice>{};

    try {
      // دستگاه‌های قبلاً جفت‌شده
      for (final d in await _bt.bondedDevices ?? <BluetoothDevice>[]) {
        found[d.address] =
            FoundDevice(name: d.name ?? d.address, id: d.address);
      }
      devices.value = found.values.toList();

      await _scanSub?.cancel();
      _scanSub = _bt.scanResults.listen((d) {
        found[d.address] =
            FoundDevice(name: d.name ?? d.address, id: d.address);
        devices.value = found.values.toList();
      });
      _bt.startScan();
      await Future.delayed(const Duration(seconds: 12));
      _bt.stopScan();
    } catch (e) {
      addLog('scan failed: $e');
    }
    await _scanSub?.cancel();
    _scanSub = null;
    if (state.value == ConnState.scanning) state.value = ConnState.disconnected;
  }

  // ---- اتصال --------------------------------------------------------------

  @override
  Future<void> connect(FoundDevice d) async {
    _want = true;
    _address = d.id;
    try {
      _bt.stopScan();
    } catch (_) {}
    await _open();
  }

  Future<void> autoConnectLast() async {
    final id = lastDeviceId.value;
    if (id == null) return;
    _want = true;
    _address = id;
    await _open();
  }

  Future<void> _open() async {
    _retry?.cancel();
    final addr = _address;
    if (addr == null) return;
    if (state.value == ConnState.connected ||
        state.value == ConnState.connecting) {
      return;
    }

    state.value = ConnState.connecting;
    try {
      _conn = await _bt.connect(addr);
    } catch (e) {
      addLog('connect failed: $e');
      state.value = ConnState.disconnected;
      _scheduleRetry();
      return;
    }
    if (_conn == null) {
      addLog('connect failed (null)');
      state.value = ConnState.disconnected;
      _scheduleRetry();
      return;
    }

    lastDeviceId.value = addr;
    addLog('connected to $addr');
    state.value = ConnState.connected;

    _buf.clear();
    _inSub = _conn!.input?.listen(
      _onBytes,
      onDone: () {
        addLog('disconnected');
        _cleanup();
        state.value = ConnState.disconnected;
        _scheduleRetry();
      },
      onError: (Object e) => addLog('read error: $e'),
    );
  }

  // ---- دریافت داده --------------------------------------------------------

  void _onBytes(Uint8List data) {
    _buf.write(latin1.decode(data)); // 0xAF/0x5F برای over/under-range
    var text = _buf.toString();
    int idx;
    while ((idx = text.indexOf('\n')) >= 0) {
      final line = text.substring(0, idx).replaceAll('\r', '');
      text = text.substring(idx + 1);
      if (line.isNotEmpty) _onLine(line);
    }
    _buf
      ..clear()
      ..write(text);
  }

  void _onLine(String line) {
    emitRaw(RawPacket('spp', line.codeUnits));
    if (line.length < 5) return;

    final packet = line[1]; // C, H, 3, 4, 5, 0
    final mode = line[3]; // I,P,V,A,S  یا E/T در ترمینیشن

    // Handshake طبق دفترچه: Hold، Heartbeat، ترمینیشن Burst/Latched
    if (packet == 'H' || packet == '0' || mode == 'E' || mode == 'T') {
      _send('*');
    }

    // ماشه فشرده (دفترچه: C، دستگاه شما: 1) یا Hold (H)
    if (packet == 'C' || packet == '1' || packet == 'H') {
      final v = CyclopsParser.parseCyclopsLine(line);
      if (v == null) return; // زیر/بالای محدوده
      _lastLive = v;
      _release?.cancel();
      if (packet == 'H') {
        _commit();
      } else {
        _release = Timer(const Duration(milliseconds: 1200), _commit);
      }
    }
  }

  void _commit() {
    _release?.cancel();
    final v = _lastLive;
    _lastLive = null;
    if (v != null) emitReading(v);
  }

  void _send(String s) {
    try {
      _conn?.output.add(Uint8List.fromList(latin1.encode(s)));
    } catch (e) {
      addLog('send failed: $e');
    }
  }

  // ---- کمکی ---------------------------------------------------------------

  void _scheduleRetry() {
    if (!_want) return;
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 3), _open);
  }

  void _cleanup() {
    _release?.cancel();
    _inSub?.cancel();
    _inSub = null;
    _conn = null;
  }

  @override
  Future<void> disconnect() async {
    _want = false;
    _retry?.cancel();
    final c = _conn;
    _cleanup();
    try {
      await c?.close();
    } catch (_) {}
    state.value = ConnState.disconnected;
  }
}
