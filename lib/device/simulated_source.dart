import 'dart:math';

import 'temperature_source.dart';

/// Fake device for developing the UI without the pyrometer.
class SimulatedSource extends TemperatureSource {
  final _rnd = Random();

  @override
  Future<void> startScan() async {
    devices.value = const [FoundDevice(name: 'Simulator', id: 'SIM')];
  }

  @override
  Future<void> connect(FoundDevice d) async {
    state.value = ConnState.connected;
  }

  @override
  Future<void> disconnect() async {
    state.value = ConnState.disconnected;
  }

  void trigger() {
    if (state.value != ConnState.connected) return;
    final t = 780 + _rnd.nextDouble() * 170;
    emitReading(double.parse(t.toStringAsFixed(1)));
  }
}
