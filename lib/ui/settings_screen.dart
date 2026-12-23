import 'package:flutter/material.dart';

import '../app_state.dart';
import '../device/cyclops_parser.dart';

/// Feedback settings + the decoder/debug tools used to discover the real
/// packet format of the pyrometer.
class SettingsScreen extends StatefulWidget {
  final AppState s;
  const SettingsScreen(this.s, {super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _settleCtl;
  late final TextEditingController _operatorCtl;
  late final TextEditingController _shiftCtl;
  final _offsetCtl = TextEditingController(text: CyclopsParser.offset.toString());
  final _filterCtl = TextEditingController(text: CyclopsParser.charFilter);

  @override
  void initState() {
    super.initState();
    _settleCtl = TextEditingController(text: widget.s.settleMs.toString());
    _operatorCtl = TextEditingController(text: widget.s.operatorName);
    _shiftCtl = TextEditingController(text: widget.s.shift);
  }

  @override
  void dispose() {
    _settleCtl.dispose();
    _operatorCtl.dispose();
    _shiftCtl.dispose();
    _offsetCtl.dispose();
    _filterCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12);
    const bold = TextStyle(fontWeight: FontWeight.bold);
    return ListenableBuilder(
      listenable: Listenable.merge([s, s.ble.log, s.spp.log]),
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('General', style: bold),
            TextField(
              controller: _operatorCtl,
              decoration: const InputDecoration(labelText: 'Operator'),
              onChanged: (v) => s.updateSettings(operatorName: v),
            ),
            TextField(
              controller: _shiftCtl,
              decoration: const InputDecoration(labelText: 'Shift'),
              onChanged: (v) => s.updateSettings(shift: v),
            ),
            const SizedBox(height: 24),
            const Text('Feedback', style: bold),
            SwitchListTile(
              title: const Text('Bluetooth Classic (SPP) – Cyclops L'),
              subtitle: const Text('خاموش = BLE'),
              value: s.useClassic,
              onChanged: s.setTransport,
            ),
            SwitchListTile(
              title: const Text('Voice: announce next position'),
              value: s.feedback.voice,
              onChanged: (v) => s.updateSettings(voice: v),
            ),
            SwitchListTile(
              title: const Text('Voice: also read the temperature'),
              value: s.feedback.readback,
              onChanged: (v) => s.updateSettings(readback: v),
            ),
            SwitchListTile(
              title: const Text('Vibration'),
              value: s.feedback.vibrate,
              onChanged: (v) => s.updateSettings(vibrate: v),
            ),
            TextField(
              controller: _settleCtl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Save reading after quiet period (ms, 0 = immediately)',
                helperText:
                    'If the device sends several packets while the trigger is held, only the last one is saved.',
              ),
              onChanged: (v) => s.updateSettings(settle: int.tryParse(v) ?? 400),
            ),
            const SizedBox(height: 24),
            const Text('Decoder (find the temperature in the BLE packets)', style: bold),
            for (final m in ParseMode.values)
              ListTile(
                dense: true,
                leading: Icon(CyclopsParser.mode == m
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked),
                title: Text(m.label),
                onTap: () {
                  CyclopsParser.mode = m;
                  setState(() {});
                },
              ),
            TextField(
              controller: _offsetCtl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Byte offset'),
              onChanged: (v) => CyclopsParser.offset = int.tryParse(v) ?? 0,
            ),
            TextField(
              controller: _filterCtl,
              decoration: const InputDecoration(
                  labelText: 'Characteristic UUID filter (substring, empty = all)'),
              onChanged: (v) => CyclopsParser.charFilter = v,
            ),
            const SizedBox(height: 16),
            const Text('Raw packets (newest first)', style: bold),
            for (final p in s.rawLog)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                      '${p.charUuid.length > 8 ? p.charUuid.substring(0, 8) : p.charUuid}  '
                      '${CyclopsParser.hex(p.bytes)}  '
                      '${String.fromCharCodes(p.bytes.where((b) => b >= 32 && b < 127))}',
                      style: mono),
                  Text(CyclopsParser.candidates(p.bytes).join('   '),
                      style: const TextStyle(fontSize: 11)),
                ]),
              ),
            const SizedBox(height: 16),
            const Text('GATT / connection log', style: bold),
            for (final line in s.source.log.value.reversed) Text(line, style: mono),
          ],
        );
      },
    );
  }
}
