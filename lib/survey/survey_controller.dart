import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../models/survey.dart';
import '../services/feedback.dart';

/// Knows which tube/wall of which peep door is next, saves every reading in
/// that slot and moves on by itself.
class SurveyController extends ChangeNotifier {
  SurveyController(this.db, this.feedback);

  final AppDb db;
  final FeedbackService feedback;

  Survey? current;
  List<SurveyReading> readings = [];
  List<Survey> all = [];
  Map<int, int> counts = {};
  SurveyReading? last;
  Future<void> _chain = Future.value();

  bool get active => current != null && !current!.finished;

  double get progress {
    final s = current;
    if (s == null) return 0;
    final doors = readings.map((r) => r.door).toSet().length;
    return (doors / s.maxDoor).clamp(0.0, 1.0);
  }

  Future<void> load() async {
    all = await db.surveys();
    counts = await db.counts();
    current = await db.activeSurvey();
    readings = current == null ? [] : await db.readingsOf(current!.id!);
    last = readings.isEmpty ? null : readings.last;
    notifyListeners();
  }

  Future<void> _refreshList() async {
    all = await db.surveys();
    counts = await db.counts();
  }

    /// لیست بررسی‌ها را دوباره از دیتابیس می‌خواند (هنگام ورود به تب Data).
  Future<void> reloadList() async {
    await _refreshList();
    notifyListeners();
  }

  Future<void> deleteAll() async {
    await db.deleteAllSurveys();
    current = null;
    readings = [];
    last = null;
    await _refreshList();
    notifyListeners();
  }

  String _where(Survey s) => 'Door ${s.curDoor}, ${slotName(s.currentTube)}';

  // ---- starting / stopping -------------------------------------------------

  Future<void> start(Survey s) async {
    final old = current;
    if (old != null && !old.finished) {
      old.finished = true;
      await db.updateSurvey(old);
    }
    if (s.quick && s.alternate && !s.doorIncluded(s.curDoor)) {
      s.curDoor = (s.curDoor + (s.ascending ? 1 : -1)).clamp(1, s.maxDoor);
    }
    s.id = await db.insertSurvey(s);
    current = s;
    readings = [];
    last = null;
    await _refreshList();
    feedback.say('Survey started. ${_where(s)}');
    notifyListeners();
  }

  Future<void> resume(Survey target) async {
    final old = current;
    if (old != null && !old.finished && old.id != target.id) {
      old.finished = true;
      await db.updateSurvey(old);
    }
    target.finished = false;
    await db.updateSurvey(target);
    current = target;
    readings = await db.readingsOf(target.id!);
    last = readings.isEmpty ? null : readings.last;
    await _refreshList();
    feedback.say('Resumed. ${_where(target)}');
    notifyListeners();
  }

  Future<void> finish() async {
    final s = current;
    if (s == null) return;
    s.finished = true;
    await db.updateSurvey(s);
    await _refreshList();
    notifyListeners();
  }

  Future<void> deleteSurvey(Survey s) async {
    await db.deleteSurvey(s.id!);
    if (current?.id == s.id) {
      current = null;
      readings = [];
      last = null;
    }
    await _refreshList();
    notifyListeners();
  }

  // ---- recording -----------------------------------------------------------

  Future<void> record(double temp, String source) {
    _chain = _chain.then((_) => _record(temp, source)).catchError((Object e) {
      debugPrint('record error: $e');
    });
    return _chain;
  }

  Future<void> _record(double temp, String source) async {
    final s = current;
    if (s == null || s.finished) {
      feedback.buzzError();
      feedback.say(s == null ? 'No active survey' : 'Survey finished');
      return;
    }
    final doorBefore = s.curDoor;
    final tube = s.currentTube;
    await db.deleteReadingAt(s.id!, doorBefore, tube);
    final r = SurveyReading(
      surveyId: s.id!,
      time: DateTime.now(),
      tempC: temp,
      door: doorBefore,
      tube: tube,
      source: source,
    );
    final id = await db.insertReading(r);
    final saved = r.withId(id);
    readings.removeWhere((x) => x.door == r.door && x.tube == r.tube);
    readings.add(saved);
    last = saved;
    counts[s.id!] = readings.length;

    _advance(s);
    await db.updateSurvey(s);
    await _refreshList();

    final prefix = feedback.readback ? '${temp.round()}. ' : '';
    if (s.finished) {
      feedback.buzzDone();
      feedback.say('${prefix}Chamber complete');
    } else {
      feedback.buzzOk();
      feedback.say(s.curDoor != doorBefore
          ? '$prefix${_where(s)}'
          : '$prefix${slotName(s.currentTube)}');
    }
    notifyListeners();
  }

  void _advance(Survey s) {
    final slots = s.slotsAt(s.curDoor);
    if (s.curSlot + 1 < slots.length) {
      s.curSlot++;
    } else {
      _nextDoor(s);
    }
  }

  void _nextDoor(Survey s) {
    final n = s.curDoor + (s.ascending ? 1 : -1) * s.doorStep;
    if (n < 1 || n > s.maxDoor) {
      s.finished = true;
      s.curSlot = 0;
    } else {
      s.curDoor = n;
      s.curSlot = 0;
    }
  }

  // ---- corrections ---------------------------------------------------------

  Future<void> undo() async {
    final s = current;
    if (s == null || readings.isEmpty) return;
    final lastR = readings.reduce((a, b) => a.time.isAfter(b.time) ? a : b);
    await db.deleteReading(lastR.id!);
    readings.remove(lastR);
    last = readings.isEmpty ? null : readings.last;
    counts[s.id!] = readings.length;
    s.finished = false;
    s.curDoor = lastR.door;
    if (lastR.tube > s.tubesAt(lastR.door) && !s.quick) {
      s.doorTubes[lastR.door] = lastR.tube;
    }
    final idx = s.slotsAt(lastR.door).indexOf(lastR.tube);
    s.curSlot = idx < 0 ? 0 : idx;
    await db.updateSurvey(s);
    feedback.say('Undone. ${_where(s)}');
    notifyListeners();
  }

  Future<void> skip() async {
    final s = current;
    if (s == null || s.finished) return;
    _advance(s);
    await db.updateSurvey(s);
    feedback.say(s.finished ? 'Chamber complete' : _where(s));
    notifyListeners();
  }

  Future<void> nextDoor() async {
    final s = current;
    if (s == null || s.finished) return;
    _nextDoor(s);
    await db.updateSurvey(s);
    feedback.say(s.finished ? 'Chamber complete' : _where(s));
    notifyListeners();
  }

  Future<void> extraTube() async {
    final s = current;
    if (s == null || s.finished || s.quick) return;
    final n = s.tubesAt(s.curDoor) + 1;
    s.doorTubes[s.curDoor] = n;
    s.curSlot = s.slotsAt(s.curDoor).indexOf(n);
    await db.updateSurvey(s);
    feedback.say('Extra tube. ${_where(s)}');
    notifyListeners();
  }

  Future<void> goToDoor(int door) async {
    final s = current;
    if (s == null) return;
    s.curDoor = door.clamp(1, s.maxDoor);
    s.curSlot = 0;
    s.finished = false;
    await db.updateSurvey(s);
    feedback.say(_where(s));
    notifyListeners();
  }

  // ---- quick scan options (can be changed during a survey) -----------------

  Future<void> setQuick(bool q) async {
    final s = current;
    if (s == null || s.finished) return;
    s.quick = q;
    s.curSlot = 0;
    await db.updateSurvey(s);
    feedback.say(q ? 'Quick scan. ${_where(s)}' : 'Full survey. ${_where(s)}');
    notifyListeners();
  }

  Future<void> setQuickTube(int t) async {
    final s = current;
    if (s == null) return;
    s.quickTube = t;
    s.curSlot = 0;
    await db.updateSurvey(s);
    notifyListeners();
  }

  Future<void> setQuickWall(bool w) async {
    final s = current;
    if (s == null) return;
    s.quickWall = w;
    s.curSlot = 0;
    await db.updateSurvey(s);
    notifyListeners();
  }
}
