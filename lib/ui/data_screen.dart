import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../app_state.dart';
import '../models/survey.dart';
import '../models/formula.dart';

class DataScreen extends StatelessWidget {
  final AppState s;
  const DataScreen(this.s, {super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final list = s.survey.all;
        // دو ردیف ثابت بالا (عنوان+منو، Saved files) + بررسی‌ها
        final count = list.isEmpty ? 4 : list.length + 3;
        return ScrollConfiguration(
          // افکت کشیده‌شدن/درخشش لبه خاموش
          behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
          child: ListView.builder(
            // اسکرول فقط تا انتهای داده
            physics: const ClampingScrollPhysics(),
            itemCount: count,
            itemBuilder: (context, i) {
              if (i == 0) {
                return ListTile(
                  title: const Text('Surveys',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'all_csv') await _saveAllCsv(context, s);
                      if (v == 'all_excel') await _saveAllExcel(context, s);
                      if (v == 'delete_all') await _deleteAll(context, s);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'all_csv', child: Text('Save all in CSV')),
                      PopupMenuItem(value: 'all_excel', child: Text('Save all in Excel')),
                      PopupMenuItem(value: 'delete_all', child: Text('Delete All')),
                    ],
                  ),
                );
              }
              if (i == 1) {
                return ListTile(
                  leading: const Icon(Icons.grid_on),
                  title: const Text('Export Excel – all 4 chambers'),
                  subtitle: const Text(
                      'Latest survey of each reformer / chamber in one file'),
                  onTap: () => _saveAllExcel(context, s),
                );
              }
              if (i == 2) {
                return ListTile(
                  leading: const Icon(Icons.folder_open),
                  title: const Text('Saved files'),
                  subtitle: const Text('Open, share or copy exported files'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => ExportsPage(s)),
                  ),
                );
              }
              if (list.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('No surveys yet')),
                );
              }
              final sv = list[i - 3];
              final n = s.survey.counts[sv.id] ?? 0;
              return ListTile(
                title: Text(sv.title),
                subtitle: Text('${formatTime(sv.created)}  ·  '
                    '${sv.quick ? 'quick' : 'full'}  ·  $n readings  ·  '
                    '${sv.finished ? 'finished' : 'in progress'}'
                    '${sv.note.isEmpty ? '' : '\n${sv.note}'}'),
                isThreeLine: sv.note.isNotEmpty,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => SurveyDetailPage(s, sv)),
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'resume') await s.survey.resume(sv);
                    if (v == 'csv') await _saveCsv(context, s, sv);
                    if (v == 'excel') await _saveExcel(context, s, sv);
                    if (v == 'delete') await _confirmDelete(context, sv);
                  },
                  itemBuilder: (_) => [
                    if (sv.finished || s.survey.current?.id != sv.id)
                      const PopupMenuItem(
                          value: 'resume', child: Text('Continue this survey')),
                    const PopupMenuItem(value: 'csv', child: Text('Save as CSV')),
                    const PopupMenuItem(value: 'excel', child: Text('Save as Excel')),
                    const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(BuildContext context, Survey sv) async {
    final ok = await _confirm(
      context,
      'Delete ${sv.title}?',
      'All readings of this survey will be deleted.',
      yes: 'Delete',
    );
    if (ok) await s.survey.deleteSurvey(sv);
  }
}

class SurveyDetailPage extends StatelessWidget {
  final AppState s;
  final Survey sv;
  const SurveyDetailPage(this.s, this.sv, {super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(sv.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share),
            onPressed: () => _saveCsv(context, s, sv),
          ),
        ],
      ),
      body: FutureBuilder<List<SurveyReading>>(
        future: s.db.readingsOf(sv.id!),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return _grid(snap.data!);
        },
      ),
    );
  }

  Widget _grid(List<SurveyReading> rs) {
    if (rs.isEmpty) return const Center(child: Text('No readings'));
    final values = {for (final r in rs) (r.door, r.tube): r.tempC};
    final maxTube = rs.fold<int>(4, (m, r) => max(m, r.tube));
    final temps = rs.map((r) => r.tempC);
    final lo = temps.reduce(min), hi = temps.reduce(max);

        // Tt هر در، و کمینه/بیشینه‌ی آن
    final ttOf = <int, double>{};
    for (var d = 1; d <= sv.maxDoor; d++) {
      final v = doorTt(values, d, maxTube);
      if (v != null) ttOf[d] = v;
    }
    final ttLo = ttOf.isEmpty ? null : ttOf.values.reduce(min);
    final ttHi = ttOf.isEmpty ? null : ttOf.values.reduce(max);

    Color colorFor(double t) {
      final k = hi == lo ? 0.5 : (t - lo) / (hi - lo);
      return Color.lerp(Colors.blue.shade200, Colors.red.shade400, k)!;
    }

    Widget cell(String text,
          {Color? color, bool bold = false, Color? textColor}) =>
      Container(
        color: color,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        alignment: Alignment.center,
        child: Text(text,
            style: TextStyle(
                fontWeight: bold ? FontWeight.bold : null, color: textColor)),
      );

    final header = TableRow(children: [
      cell('Door', bold: true),
      for (var t = 1; t <= maxTube; t++) cell('T$t', bold: true),
      cell('Wall', bold: true),
      cell('Tt', bold: true),
    ]);
    final rows = [
      for (var d = 1; d <= sv.maxDoor; d++)
        TableRow(children: [
          cell('$d', bold: true),
          for (var t = 1; t <= maxTube; t++)
            values[(d, t)] == null
                ? cell('')
                : cell(values[(d, t)]!.toStringAsFixed(1), color: colorFor(values[(d, t)]!)),
          values[(d, 0)] == null
              ? cell('')
              : cell(values[(d, 0)]!.toStringAsFixed(1), color: colorFor(values[(d, 0)]!)),
          ttOf[d] == null
              ? cell('')
              : cell(ttOf[d]!.toStringAsFixed(1),
                  bold: true,
                  textColor: ttOf[d] == ttHi ? Colors.red : null),
        ]),
    ];

    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ttLo == null
                ? 'T1 = rightmost tube.  Tt: —'
                : 'T1 = rightmost tube.  Tt Min ${ttLo.toStringAsFixed(1)}  ·  '
                    'Tt Max ${ttHi!.toStringAsFixed(1)} °C'),
            const SizedBox(height: 8),
            Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder.all(color: Colors.black26),
              children: [header, ...rows],
            ),
          ]),
        ),
      ),
    );
  }
}

String _fileName(File f) => f.uri.pathSegments.last;

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}

/// پنجره‌ی تأیید (بله/خیر). true یعنی کاربر تأیید کرد.
Future<bool> _confirm(BuildContext context, String title, String message,
    {String yes = 'Yes', String no = 'No'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  return ok == true;
}

/// پیام «ذخیره شد» با دکمه‌ی View که صفحه‌ی Saved files را باز می‌کند.
void _notifySaved(BuildContext context, AppState s, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(message),
    action: SnackBarAction(
      label: 'View',
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ExportsPage(s)),
      ),
    ),
  ));
}

Future<void> _saveCsv(BuildContext context, AppState s, Survey sv) async {
  final ok = await _confirm(context, 'Save as CSV',
      'Are you sure you want to save this file in CSV format?');
  if (!ok) return;
  final files = await s.exportSurvey(sv);
  if (!context.mounted) return;
  _notifySaved(context, s,
      'Saved in the Saved files folder:\n${files.map(_fileName).join('\n')}');
}

Future<void> _saveExcel(BuildContext context, AppState s, Survey sv) async {
  final ok = await _confirm(context, 'Save as Excel',
      'Are you sure you want to save this file in xlsx format?');
  if (!ok) return;
  final (file, warnings) = await s.exportExcel(sv);
  if (!context.mounted) return;
  if (file == null) {
    _snack(context, warnings.join('\n'));
    return;
  }
  _notifySaved(
      context,
      s,
      ['Saved in the Saved files folder:', _fileName(file), ...warnings]
          .join('\n'));
}

Future<void> _saveAllCsv(BuildContext context, AppState s) async {
  final n = s.survey.all.length;
  if (n == 0) {
    _snack(context, 'No surveys to save');
    return;
  }
  final ok = await _confirm(context, 'Save all in CSV',
      'Save all $n surveys as CSV files (2 files each)?');
  if (!ok) return;
  final files = await s.exportAllCsv();
  if (!context.mounted) return;
  _notifySaved(
      context, s, '${files.length} files saved in the Saved files folder.');
}

Future<void> _saveAllExcel(BuildContext context, AppState s) async {
  // آخرین بررسی‌ای که خوانش دارد، برای هر ریفرمر/چمبر
  final latest = <(int, int), Survey>{};
  for (final sv in s.survey.all) {
    if ((s.survey.counts[sv.id] ?? 0) == 0) continue;
    latest.putIfAbsent((sv.reformer, sv.chamber), () => sv);
  }
  if (latest.isEmpty) {
    _snack(context, 'No data to save');
    return;
  }

  // چمبرهای بدون داده یا ناقص
  final issues = <String>[];
  for (var r = 1; r <= 2; r++) {
    for (var c = 1; c <= 2; c++) {
      final sv = latest[(r, c)];
      final label = 'Reformer $r · Chamber $c';
      if (sv == null) {
        issues.add('$label: no data');
      } else if (!sv.finished) {
        issues.add('$label: incomplete (survey still in progress)');
      }
    }
  }

  final ok = await _confirm(
    context,
    'Save all in Excel',
    'Save the latest survey of each reformer / chamber in one Excel file?'
        '${issues.isEmpty ? '' : '\n\n${issues.join('\n')}'}',
  );
  if (!ok || !context.mounted) return;

  final (file, warnings) = await s.exportExcelAll();
  if (!context.mounted) return;
  if (file == null) {
    _snack(context, warnings.join('\n'));
    return;
  }
  // «No survey for ...» قبلاً در پنجره‌ی تأیید گفته شد، پس تکرار نمی‌شود
  final extra = warnings.where((w) => !w.startsWith('No survey for'));
  _notifySaved(
      context,
      s,
      ['Saved in the Saved files folder:', _fileName(file), ...extra]
          .join('\n'));
}

Future<void> _deleteAll(BuildContext context, AppState s) async {
  final ok = await _confirm(
    context,
    'Delete all surveys?',
    'All surveys and their readings will be deleted. '
        'Saved files are not affected. This cannot be undone.',
    yes: 'Delete all',
  );
  if (ok) await s.survey.deleteAll();
}

class ExportsPage extends StatefulWidget {
  final AppState s;
  const ExportsPage(this.s, {super.key});

  @override
  State<ExportsPage> createState() => _ExportsPageState();
}

class _ExportsPageState extends State<ExportsPage> {
  late Future<List<File>> _files = widget.s.savedExports();

  void _reload() => setState(() => _files = widget.s.savedExports());

  Future<void> _saveCopy(File f) async {
    final path = await FilePicker.saveFile(
      dialogTitle: 'Save a copy',
      fileName: _fileName(f),
      bytes: await f.readAsBytes(),
    );
    if (path != null && mounted) {
      _snack(context, 'Copy saved');
    }
  }

  Future<void> _delete(File f) async {
    final ok = await _confirm(context, 'Delete file?', _fileName(f),
        yes: 'Delete');
    if (!ok || !mounted) return;
    await f.delete();
    _reload();
  }

  Future<void> _deleteAll() async {
    final ok = await _confirm(
      context,
      'Delete all files?',
      'All saved files will be deleted. This cannot be undone.',
      yes: 'Delete all',
    );
    if (!ok || !mounted) return;
    await widget.s.deleteAllExports();
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Saved files'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'delete_all') await _deleteAll();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'delete_all', child: Text('Delete All')),
            ],
          ),
        ],
      ),
      body: FutureBuilder<List<File>>(
        future: _files,
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final files = snap.data!;
          if (files.isEmpty) {
            return const Center(child: Text('No saved files yet'));
          }
          return ScrollConfiguration(
            behavior:
                ScrollConfiguration.of(context).copyWith(overscroll: false),
            child: ListView.builder(
              physics: const ClampingScrollPhysics(),
              itemCount: files.length,
              itemBuilder: (context, i) {
                final f = files[i];
                final st = f.statSync();
                return ListTile(
                  leading: Icon(_fileName(f).endsWith('.xlsx')
                      ? Icons.grid_on
                      : Icons.description),
                  title: Text(_fileName(f)),
                  subtitle: Text('${formatTime(st.modified)}  ·  '
                      '${(st.size / 1024).toStringAsFixed(1)} KB'),
                  onTap: () => OpenFilex.open(f.path),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'open') await OpenFilex.open(f.path);
                      if (v == 'share') await Share.shareXFiles([XFile(f.path)]);
                      if (v == 'copy') await _saveCopy(f);
                      if (v == 'delete') await _delete(f);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'open', child: Text('Open')),
                      PopupMenuItem(value: 'share', child: Text('Share')),
                      PopupMenuItem(value: 'copy', child: Text('Save copy…')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

