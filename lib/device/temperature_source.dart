import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

enum ConnState { disconnected, scanning, connecting, connected }

class FoundDevice {
  final String name;
  final String id;
  final BluetoothDevice? device;
  const FoundDevice({required this.name, required this.id, this.device});
}

class RawPacket {
  final String charUuid;
  final List<int> bytes;
  final DateTime time;
  RawPacket(this.charUuid, this.bytes) : time = DateTime.now();
}

/// Anything that can deliver a temperature each time the trigger is pressed.
abstract class TemperatureSource {
  final ValueNotifier<ConnState> state = ValueNotifier(ConnState.disconnected);
  final ValueNotifier<List<FoundDevice>> devices = ValueNotifier(const []);
  final ValueNotifier<List<String>> log = ValueNotifier(const []);

  final _readings = StreamController<double>.broadcast();
  final _raw = StreamController<RawPacket>.broadcast();

  Stream<double> get readings => _readings.stream;
  Stream<RawPacket> get rawPackets => _raw.stream;

  void emitReading(double v) => _readings.add(v);
  void emitRaw(RawPacket p) => _raw.add(p);

  void addLog(String s) {
    final l = [...log.value, s];
    log.value = l.length > 300 ? l.sublist(l.length - 300) : l;
  }

  Future<void> startScan();
  Future<void> connect(FoundDevice d);
  Future<void> disconnect();
}
