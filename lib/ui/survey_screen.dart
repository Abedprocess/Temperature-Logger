import 'package:flutter/material.dart';

import '../app_state.dart';
import '../device/temperature_source.dart';
import '../models/survey.dart';
import '../services/keep_alive.dart';

class SurveyScreen extends StatefulWidget {
  final AppState s;
  final VoidCallback? onOpenData;
  const SurveyScreen(this.s, {super.key, this.onOpenData});

  @override
  State<SurveyScreen> createState() => _SurveyScreenState();
}

class _SurveyScreenState extends State<SurveyScreen> {
  // new-survey form
  int reformer = 1, chamber = 1, startDoor = 1, tubes = 4, quickTube = 1;
  bool asc = true, wallLast = true, quickWall = false;
  bool alternate = false, oddTubes = true;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return ListenableBuilder(
      listenable: Listenable.merge([
        s,
        s.ble.state,
        s.ble.devices,
        s.spp.state,
        s.spp.devices,
        s.sim.state,
      ]),
      builder: (context, _) {
        final cur = s.survey.current;
        final active = s.survey.active;
        final quick = active ? cur!.quick : s.formQuick;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            _connectionCard(s),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                    value: false,
                    label: Text('اسکین کامل'),
                    icon: Icon(Icons.view_list)),
                ButtonSegment(
                    value: true,
                    label: Text('اسکین سریع'),
                    icon: Icon(Icons.bolt)),
              ],
              selected: {quick},
              onSelectionChanged: (v) => s.setQuick(v.first),
            ),
            const SizedBox(height: 12),
            if (active)
              ..._activeView(s, cur!)
            else ...[
              if (cur != null) _finishedBanner(cur),
              ..._form(s, quick),
            ],
          ],
        );
      },
    );
  }

  // ---- device connection ------------------------------------------------------

  String? _lastId(AppState s) =>
      s.useClassic ? s.spp.lastDeviceId.value : s.ble.lastDeviceId.value;

  VoidCallback _reconnect(AppState s) =>
      s.useClassic ? s.spp.autoConnectLast : s.ble.autoConnectLast;

  Widget _connectionCard(AppState s) {
    final state = s.source.state.value;
    final connected = state == ConnState.connected;
    return Card(
      child: ExpansionTile(
        key: ValueKey('conn-${s.useSim}-${s.useClassic}-$connected'),
        initiallyExpanded: !connected,
        leading: Icon(
            connected ? Icons.bluetooth_connected : Icons.bluetooth_disabled),
        title: Text(connected ? 'دستگاه متصل است' : 'دستگاه: ${state.name}'),
        childrenPadding: const EdgeInsets.all(12),
        children: [
          SwitchListTile(
            title: const Text('شبیه‌ساز (بدون دستگاه)'),
            value: s.useSim,
            onChanged: s.setSim,
          ),
          if (s.useSim)
            Wrap(spacing: 8, children: [
              FilledButton(
                onPressed: () => connected
                    ? s.sim.disconnect()
                    : s.sim.connect(
                        const FoundDevice(name: 'Simulator', id: 'SIM')),
                child: Text(connected ? 'Disconnect' : 'Connect'),
              ),
            ])
          else ...[
            Wrap(spacing: 8, children: [
              FilledButton(
                onPressed:
                    state == ConnState.scanning ? null : s.source.startScan,
                child: const Text('جست‌وجو'),
              ),
              OutlinedButton(
                  onPressed: s.source.disconnect,
                  child: const Text('قطع اتصال')),
              if (_lastId(s) != null)
                OutlinedButton(
                  onPressed: _reconnect(s),
                  child: const Text('اتصال مجدد به آخرین دستگاه'),
                ),
            ]),
            for (final d in s.source.devices.value)
              ListTile(
                title: Text(d.name),
                subtitle: Text(d.id),
                onTap: () => s.source.connect(d),
              ),
          ],
        ],
      ),
    );
  }

  // ---- active survey ------------------------------------------------------------

  List<Widget> _activeView(AppState s, Survey cur) {
    final sv = s.survey;
    final last = sv.last;
    final theme = Theme.of(context);
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text('${cur.title}  ·  ${cur.quick ? 'اسکین سریع' : 'اسکین کامل'}'),
            const SizedBox(height: 4),
            Text('Peep Hole ${cur.curDoor} / ${cur.maxDoor}',
                style: theme.textTheme.headlineMedium),
            Text(
              cur.currentTube == 0 ? 'WALL' : 'TUBE ${cur.currentTube}',
              style: theme.textTheme.displaySmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            if (cur.currentTube != 0)
              const Text('(شماره‌گذاری Tube ها از راست به چپ است)'),
            const SizedBox(height: 8),
            Text(
              s.live == null ? '— °C' : '${s.live!.toStringAsFixed(1)} °C',
              style: const TextStyle(fontSize: 44, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: sv.progress),
            const SizedBox(height: 4),
            Text(
              '${sv.readings.length} دمای ثبت‌شده · ${sv.progress * 100.0}%',
            ),
            if (last != null)
              Text(
                'آخرین Peep Hole: ${last.door} ${slotName(last.tube)} = ${last.tempC.toStringAsFixed(1)} °C',
              ),
          ]),
        ),
      ),
      if (cur.quick)
        Row(children: [
          const Text(' Tube موردنظر (از راست): '),
          DropdownButton<int>(
            value: cur.quickTube,
            items: [
              for (var i = 1; i <= 5; i++)
                DropdownMenuItem(value: i, child: Text('$i'))
            ],
            onChanged: (v) => sv.setQuickTube(v ?? 1),
          ),
          const Spacer(),
          const Text('+ Wall'),
          Switch(value: cur.quickWall, onChanged: sv.setQuickWall),
        ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.tonalIcon(
            onPressed: sv.undo,
            icon: const Icon(Icons.undo),
            label: const Text('لغو')),
        FilledButton.tonalIcon(
            onPressed: sv.skip,
            icon: const Icon(Icons.skip_next),
            label: const Text('رد کردن')),
        FilledButton.tonalIcon(
            onPressed: sv.nextDoor,
            icon: const Icon(Icons.door_front_door),
            label: const Text('بعدی')),
        if (!cur.quick)
          FilledButton.tonalIcon(
              onPressed: sv.extraTube,
              icon: const Icon(Icons.add),
              label: const Text('افزودن Tube')),
        FilledButton.tonalIcon(
            onPressed: () => _goToDoor(cur),
            icon: const Icon(Icons.pin_drop),
            label: const Text('برو به')),
        OutlinedButton.icon(
            onPressed: sv.finish,
            icon: const Icon(Icons.flag),
            label: const Text('پایان بازرسی')),
      ]),
      if (s.useSim) ...[
        const SizedBox(height: 12),
        FilledButton(
          onPressed:
              s.sim.state.value == ConnState.connected ? s.sim.trigger : null,
          child: const Text('ثبت دما'),
        ),
      ],
    ];
  }

  Future<void> _goToDoor(Survey cur) async {
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('برو به Peep Hole'),
        content: Wrap(spacing: 6, runSpacing: 6, children: [
          for (var d = 1; d <= cur.maxDoor; d++)
            OutlinedButton(
                onPressed: () => Navigator.pop(ctx, d), child: Text('$d')),
        ]),
      ),
    );
    if (n != null) await widget.s.survey.goToDoor(n);
  }

  Widget _finishedBanner(Survey cur) => Card(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: ListTile(
          leading: const Icon(Icons.check_circle),
          title: Text('${cur.title} تکمیل شد'),
          subtitle: const Text('برای مشاهده داده‌ها کلیک کنید.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: widget.onOpenData,
        ),
      );

  // ---- new survey form ------------------------------------------------------------

  Widget _row(String label, Widget child) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: 130, child: Text(label)),
          Expanded(child: child)
        ]),
      );

  List<Widget> _form(AppState s, bool quick) {
    return [
      Text('بازرسی جدید', style: Theme.of(context).textTheme.titleMedium),
      _row(
        'Reformer',
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 1, label: Text('1')),
            ButtonSegment(value: 2, label: Text('2')),
          ],
          selected: {reformer},
          onSelectionChanged: (v) => setState(() => reformer = v.first),
        ),
      ),
      _row(
        'Chamber',
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 1, label: Text('1')),
            ButtonSegment(value: 2, label: Text('2')),
          ],
          selected: {chamber},
          onSelectionChanged: (v) => setState(() => chamber = v.first),
        ),
      ),
      if (quick) ...[
        _row(
          'Peep Hole',
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('کامل')),
              ButtonSegment(value: true, label: Text('یکی در میان')),
            ],
            selected: {alternate},
            onSelectionChanged: (v) => setState(() => alternate = v.first),
          ),
        ),
        if (alternate)
          _row(
            'کدام دریچه‌ها؟',
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('فرد')),
                ButtonSegment(value: false, label: Text('زوج')),
              ],
              selected: {oddTubes},
              onSelectionChanged: (v) => setState(() => oddTubes = v.first),
            ),
          ),
      ],
      _row(
        'جهت',
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('1 → 21')),
            ButtonSegment(value: false, label: Text('21 → 1')),
          ],
          selected: {asc},
          onSelectionChanged: (v) => setState(() {
            asc = v.first;
            startDoor = asc ? 1 : 21;
          }),
        ),
      ),
      _row(
        'شروع از Peep Hole',
        DropdownButton<int>(
          value: startDoor,
          items: [
            for (var i = 1; i <= 21; i++)
              DropdownMenuItem(value: i, child: Text('$i'))
          ],
          onChanged: (v) => setState(() => startDoor = v ?? 1),
        ),
      ),
      if (!quick)
        _row(
          'تعداد Tube',
          DropdownButton<int>(
            value: tubes,
            items: [
              for (var i = 1; i <= 5; i++)
                DropdownMenuItem(value: i, child: Text('$i'))
            ],
            onChanged: (v) => setState(() => tubes = v ?? 4),
          ),
        ),
      if (quick) ...[
        _row(
          'شمارنده Tube (از راست)',
          DropdownButton<int>(
            value: quickTube,
            items: [
              for (var i = 1; i <= 5; i++)
                DropdownMenuItem(value: i, child: Text('$i'))
            ],
            onChanged: (v) => setState(() => quickTube = v ?? 1),
          ),
        ),
        SwitchListTile(
          title: const Text('دمای دیواره نیز اندازه‌گیری شود.'),
          value: quickWall,
          onChanged: (v) => setState(() => quickWall = v),
        ),
      ],
      SwitchListTile(
        title: const Text('ابتدا تیوب سپس دیواره'),
        subtitle: const Text('خاموش = ابتدا دیواره سپس تیوب'),
        value: wallLast,
        onChanged: (v) => setState(() => wallLast = v),
      ),
      TextField(
        controller: _note,
        decoration: const InputDecoration(
          labelText: 'توضیحات (ضریب نشر، نام اپراتور، علت انجام اسکین و ...)',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: () => _start(s, quick),
        icon: const Icon(Icons.play_arrow),
        label: const Text('شروع بازرسی'),
      ),
    ];
  }

  Future<void> _start(AppState s, bool quick) async {
    await BackgroundService.ensurePermissions();
    await s.survey.start(Survey(
      created: DateTime.now(),
      reformer: reformer,
      chamber: chamber,
      startDoor: startDoor,
      ascending: asc,
      quick: quick,
      tubesPerDoor: tubes,
      wallLast: wallLast,
      quickTube: quickTube,
      quickWall: quickWall,
      alternate: alternate && quick,
      oddTubes: oddTubes,
      note: _note.text,
      curDoor: startDoor,
    ));
  }
}
