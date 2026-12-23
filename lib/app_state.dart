import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'data/db.dart';
import 'device/ble_source.dart';
import 'device/classic_spp_source.dart';
import 'device/simulated_source.dart';
import 'device/temperature_source.dart';
import 'models/survey.dart';
import 'models/formula.dart';
import 'services/feedback.dart';
import 'services/keep_alive.dart';
import 'survey/survey_controller.dart';

class AppState extends ChangeNotifier {
  final AppDb db = AppDb();
  final BleSource ble = BleSource();
  final ClassicSppSource spp = ClassicSppSource();
  bool useClassic = true; // Cyclops L = بلوتوث Classic
  final SimulatedSource sim = SimulatedSource();
  final FeedbackService feedback = FeedbackService();
  late final SurveyController survey = SurveyController(db, feedback);
  SharedPreferences? _prefs;

  bool useSim = false;
  bool formQuick = false; // quick-scan choice used when no survey is active
  double? live;
  int settleMs = 400; // wait this long after the last packet before saving
  String operatorName = '';
  String shift = '';
  List<RawPacket> rawLog = [];

  Timer? _settle;
  double? _pending;
  String _pendingSrc = 'BLE';
  String? _lastNote;

  TemperatureSource get source => useSim ? sim : (useClassic ? spp : ble);

  AppState() {
    ble.readings.listen((t) => _onTemp(t, 'BLE'));
    sim.readings.listen((t) => _onTemp(t, 'SIM'));
    spp.readings.listen((t) => _onTemp(t, 'SPP'));
    spp.rawPackets.listen((p) {
      rawLog = [p, ...rawLog].take(100).toList();
      notifyListeners();
    });
    ble.rawPackets.listen((p) {
      rawLog = [p, ...rawLog].take(100).toList();
      notifyListeners();
    });
    survey.addListener(() {
      _syncService();
      notifyListeners();
    });
  }

  Future<void> init() async {
    final prefs = _prefs = await SharedPreferences.getInstance();
    feedback.voice = prefs.getBool('voice') ?? true;
    feedback.vibrate = prefs.getBool('vibrate') ?? true;
    feedback.readback = prefs.getBool('readback') ?? false;
    settleMs = prefs.getInt('settle_ms') ?? 400;
    operatorName = prefs.getString('operator_name') ?? '';
    shift = prefs.getString('shift') ?? '';
    await feedback.init();
    await survey.load();

    useClassic = prefs.getBool('use_classic') ?? true;

    ble.lastDeviceId.addListener(() {
      final id = ble.lastDeviceId.value;
      if (id != null) prefs.setString('last_device', id);
    });
    spp.lastDeviceId.addListener(() {
      final id = spp.lastDeviceId.value;
      if (id != null) prefs.setString('last_spp_device', id);
    });

    if (useClassic) {
      final lastSpp = prefs.getString('last_spp_device');
      if (lastSpp != null) {
        spp.lastDeviceId.value = lastSpp;
        spp.autoConnectLast();
      }
    } else {
      final lastBle = prefs.getString('last_device');
      if (lastBle != null) {
        ble.lastDeviceId.value = lastBle;
        ble.autoConnectLast();
      }
    }
    notifyListeners();
  }

  // ---- temperature pipeline -------------------------------------------------

  void _onTemp(double t, String src) {
    live = t;
    notifyListeners();
    if (settleMs <= 0) {
      survey.record(t, src);
      return;
    }
    // While the trigger is held the device may send several packets: keep the
    // newest and save it once the stream has been quiet for settleMs.
    _pending = t;
    _pendingSrc = src;
    _settle?.cancel();
    _settle = Timer(Duration(milliseconds: settleMs), () {
      final v = _pending;
      _pending = null;
      if (v != null) survey.record(v, _pendingSrc);
    });
  }

  // ---- background service ---------------------------------------------------

  void _syncService() {
    final s = survey.current;
    if (survey.active && s != null) {
      final text =
          'R${s.reformer}-C${s.chamber} · door ${s.curDoor} · ${slotName(s.currentTube)}';
      if (text != _lastNote) {
        _lastNote = text;
        BackgroundService.start(text);
      }
    } else if (_lastNote != null) {
      _lastNote = null;
      BackgroundService.stop();
    }
  }

  // ---- settings -------------------------------------------------------------

  void setSim(bool on) {
    useSim = on;
    if (on) {
      ble.disconnect();
      spp.disconnect();
    } else {
      sim.disconnect();
    }
    notifyListeners();
  }

  void setTransport(bool classic) {
    if (useClassic == classic) return;
    useClassic = classic;
    _prefs?.setBool('use_classic', classic);
    (classic ? ble : spp).disconnect();
    notifyListeners();
  }

  void setQuick(bool q) {
    formQuick = q;
    if (survey.active) survey.setQuick(q);
    notifyListeners();
  }

  void updateSettings({
    bool? voice,
    bool? vibrate,
    bool? readback,
    int? settle,
    String? operatorName,
    String? shift,
  }) {
    if (voice != null) {
      feedback.voice = voice;
      _prefs?.setBool('voice', voice);
    }
    if (vibrate != null) {
      feedback.vibrate = vibrate;
      _prefs?.setBool('vibrate', vibrate);
    }
    if (readback != null) {
      feedback.readback = readback;
      _prefs?.setBool('readback', readback);
    }
    if (settle != null) {
      settleMs = settle;
      _prefs?.setInt('settle_ms', settle);
    }
    if (operatorName != null) {
      this.operatorName = operatorName;
      _prefs?.setString('operator_name', operatorName);
    }
    if (shift != null) {
      this.shift = shift;
      _prefs?.setString('shift', shift);
    }
    notifyListeners();
  }

  // ---- export ---------------------------------------------------------------

  /// پوشه‌ی ذخیره‌ی خروجی‌ها (داخل حافظه‌ی برنامه، بدون نیاز به مجوز)
  Future<Directory> exportsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/exports');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// فایل‌های ذخیره‌شده، جدیدترین اول
  Future<List<File>> savedExports() async {
    final d = await exportsDir();
    final files = d.listSync().whereType<File>().toList()
      ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    return files;
  }

    /// همه‌ی بررسی‌ها را (هر کدام دو فایل CSV) در پوشه‌ی Saved files ذخیره می‌کند.
  Future<List<File>> exportAllCsv() async {
    final out = <File>[];
    for (final sv in List.of(survey.all)) {
      out.addAll(await exportSurvey(sv));
    }
    return out;
  }

  Future<void> deleteAllExports() async {
    for (final f in await savedExports()) {
      await f.delete();
    }
  }

  Future<List<File>> exportSurvey(Survey sv) async {
    final rs = await db.readingsOf(sv.id!);
    final dir = await exportsDir();
    final base = 'R${sv.reformer}_C${sv.chamber}_'
        '${sv.created.year}${two(sv.created.month)}${two(sv.created.day)}_'
        '${two(sv.created.hour)}${two(sv.created.minute)}';

    final long =
        StringBuffer('reformer,chamber,door,position,temp_c,time,source\n');
    for (final r in rs) {
      final pos = r.tube == 0 ? 'wall' : 'T${r.tube}';
      long.writeln('${sv.reformer},${sv.chamber},${r.door},$pos,${r.tempC},'
          '${formatTime(r.time)},${r.source}');
    }

    final maxTube = rs.fold<int>(4, (m, r) => max(m, r.tube));
    final values = {for (final r in rs) (r.door, r.tube): r.tempC};
    final grid = StringBuffer('door');
    for (var t = 1; t <= maxTube; t++) {
      grid.write(',T$t');
    }
    grid.writeln(',wall,Tt');
    for (var d = 1; d <= sv.maxDoor; d++) {
      grid.write('$d');
      for (var t = 1; t <= maxTube; t++) {
        grid.write(',${values[(d, t)] ?? ''}');
      }
      final tt = doorTt(values, d, maxTube);
      grid.writeln(',${values[(d, 0)] ?? ''},${tt?.toStringAsFixed(1) ?? ''}');
    }

    final fLong = File('${dir.path}/${base}_long.csv')
      ..writeAsStringSync(long.toString());
    final fGrid = File('${dir.path}/${base}_grid.csv')
      ..writeAsStringSync(grid.toString());
    return [fGrid, fLong];
  }

  // ---- Excel export (fills the logsheet template) ---------------------------

  /// قالب را فقط با داده‌ی همین بررسی پر می‌کند.
  Future<(File?, List<String>)> exportExcel(Survey sv) =>
      _exportLogsheet([sv]);

  /// آخرین بررسی هر ریفرمر/چمبر را در یک فایل می‌گذارد (۴ بلوک).
  Future<(File?, List<String>)> exportExcelAll() async {
    final latest = <(int, int), Survey>{};
    for (final sv in survey.all) {
      // بررسی‌های بدون خوانش رد می‌شوند؛ از جدید به قدیم، اولین مورد هر کلید می‌ماند
      if ((survey.counts[sv.id] ?? 0) == 0) continue;
      latest.putIfAbsent((sv.reformer, sv.chamber), () => sv);
    }
    final (file, warnings) = await _exportLogsheet(latest.values.toList());
    for (var r = 1; r <= 2; r++) {
      for (var c = 1; c <= 2; c++) {
        if (!latest.containsKey((r, c))) {
          warnings.add('No survey for Reformer $r · Chamber $c');
        }
      }
    }
    return (file, warnings);
  }

  /// بلوک هر بررسی را پر می‌کند و فایل را به اشتراک می‌گذارد.
  /// فهرست هشدارها (مثلاً درهایی که جا نشدند) را برمی‌گرداند.
  Future<(File?, List<String>)> _exportLogsheet(List<Survey> list) async {
    final warnings = <String>[];
    if (list.isEmpty) return (null, ['No surveys to export']);

    final tpl = ZipDecoder().decodeBytes(
        (await rootBundle.load('assets/logsheet_template.xlsx'))
            .buffer
            .asUint8List());
    const sheetPath = 'xl/worksheets/sheet1.xml';
    var sheet = utf8.decode(
        tpl.files.firstWhere((f) => f.name == sheetPath).content as List<int>);

    String esc(String t) => t
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');

    String setCell(String xml, String ref, {num? n, String? text}) {
      final re = RegExp('<c r="$ref"( s="\\d+")?/>');
      return xml.replaceFirstMapped(re, (m) {
        final st = m.group(1) ?? '';
        if (n != null) return '<c r="$ref"$st><v>$n</v></c>';
        return '<c r="$ref"$st t="inlineStr"><is><t xml:space="preserve">'
            '${esc(text ?? '')}</t></is></c>';
      });
    }

    double r1(double x) => double.parse(x.toStringAsFixed(1));
    const cols = 'BCDEFGHIJKLMNOPQRSTUV'; // ۲۱ ستون

    // سربرگ: تاریخ و ساعت = زمان شروع جدیدترین بررسی بین بررسی‌های انتخاب‌شده
    final newest = list.reduce((a, b) => a.created.isAfter(b.created) ? a : b);
    sheet = setCell(sheet, 'N1', text: shift);
    sheet = setCell(sheet, 'P1', text: operatorName);
    sheet =
        setCell(sheet, 'T1', text: formatTime(newest.created).substring(0, 16));

    for (final sv in list) {
      final rs = await db.readingsOf(sv.id!);
      final values = {for (final r in rs) (r.door, r.tube): r.tempC};
      final maxTube = rs.fold<int>(4, (m, r) => max(m, r.tube));
      final doors = rs.map((r) => r.door).toSet().toList()..sort();

      // ردیف شروع بلوک: ریفرمر ۱ چمبر ۱ = ۳، ۱ و ۲ = ۱۳، ۲ و ۱ = ۲۳، ۲ و ۲ = ۳۳
      final top = 3 + 10 * ((sv.reformer - 1) * 2 + (sv.chamber - 1));

            var outOfRange = 0;
      for (final d in doors) {
        // ستون = شماره‌ی در: در ۱ ← B ... در ۲۱ ← V
        if (d < 1 || d > cols.length) {
          outOfRange++;
          continue;
        }
        final c = cols[d - 1];

        // بزرگ‌ترین دمای تیوب‌های این در (در Quick scan همان یک تیوب)
        double? tubeMax;
        for (var t = 1; t <= maxTube; t++) {
          final v = values[(d, t)];
          if (v != null && (tubeMax == null || v > tubeMax)) tubeMax = v;
        }
        final wall = values[(d, 0)];
        final tt = doorTt(values, d, maxTube);

        sheet = setCell(sheet, '$c$top', n: d);
        if (tubeMax != null) {
          sheet = setCell(sheet, '$c${top + 2}', n: r1(tubeMax));
        }
        if (wall != null) {
          sheet = setCell(sheet, '$c${top + 4}', n: r1(wall));
        }
        if (tt != null) {
          sheet = setCell(sheet, '$c${top + 6}', n: r1(tt));
        }
      }
      if (outOfRange > 0) {
        warnings.add('${sv.title}: $outOfRange door(s) outside 1–${cols.length}');
      }
    }

    // فایل جدید: همه‌ی بخش‌های قالب عیناً کپی می‌شود، فقط sheet1 عوض است
    final out = Archive();
    for (final f in tpl.files) {
      if (f.name == sheetPath) {
        final bytes = utf8.encode(sheet);
        out.addFile(ArchiveFile(f.name, bytes.length, bytes));
      } else {
        out.addFile(f);
      }
    }
    final List<int> zipped = ZipEncoder().encode(out);

    final dir = await exportsDir();
    final t = newest.created;
    final stamp =
        '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}';
    final name = list.length == 1
        ? 'R${list.first.reformer}_C${list.first.chamber}_${stamp}_logsheet.xlsx'
        : 'All_chambers_${stamp}_logsheet.xlsx';
    final file = File('${dir.path}/$name')..writeAsBytesSync(zipped);
    return (file, warnings);
  }
}
