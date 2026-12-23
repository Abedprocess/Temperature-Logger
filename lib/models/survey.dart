import 'dart:convert';

/// tube number 0 means "wall of the peep door"; tubes are counted from the RIGHT.
String slotName(int tube) => tube == 0 ? 'wall' : 'tube $tube';

String two(int n) => n.toString().padLeft(2, '0');

String formatTime(DateTime t) =>
    '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';

class Survey {
  int? id;
  final DateTime created;
  final int reformer; // 1 or 2
  final int chamber; // 1 or 2
  final int startDoor;
  final bool ascending;
  final int maxDoor;
  bool quick; // quick scan: only one tube per peep door
  int tubesPerDoor;
  bool wallLast;
  int quickTube;
  bool quickWall;
  bool alternate; // فقط Quick scan: یکی در میان روی درها
  bool oddTubes; // true = درهای فرد، false = درهای زوج
  String note;
  int curDoor;
  int curSlot;
  Map<int, int> doorTubes; // per-door override of the tube count ("extra tube")
  bool finished;

  Survey({
    this.id,
    required this.created,
    required this.reformer,
    required this.chamber,
    required this.startDoor,
    required this.ascending,
    this.maxDoor = 21,
    this.quick = false,
    this.tubesPerDoor = 4,
    this.wallLast = true,
    this.quickTube = 1,
    this.quickWall = false,
    this.alternate = false,
    this.oddTubes = true,
    this.note = '',
    required this.curDoor,
    this.curSlot = 0,
    Map<int, int>? doorTubes,
    this.finished = false,
  }) : doorTubes = doorTubes ?? {};

  String get title => 'Reformer $reformer · Chamber $chamber';

  int tubesAt(int door) => doorTubes[door] ?? tubesPerDoor;

  /// گام بین درها: ۲ در Quick scan یکی در میان، وگرنه ۱.
  int get doorStep => (quick && alternate) ? 2 : 1;

  /// آیا این در در این بررسی گرفته می‌شود؟
  bool doorIncluded(int door) =>
      !(quick && alternate) || door.isOdd == oddTubes;

  /// Ordered list of positions measured at [door]; 0 = wall.
  List<int> slotsAt(int door) {
    if (quick) {
      return wallLast
          ? [quickTube, if (quickWall) 0]
          : [if (quickWall) 0, quickTube];
    }
    final tubes = [for (var i = 1; i <= tubesAt(door); i++) i];
    return wallLast ? [...tubes, 0] : [0, ...tubes];
  }

  int get currentTube {
    final slots = slotsAt(curDoor);
    return slots[curSlot.clamp(0, slots.length - 1)];
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'created_ts': created.millisecondsSinceEpoch,
        'reformer': reformer,
        'chamber': chamber,
        'start_door': startDoor,
        'ascending': ascending ? 1 : 0,
        'max_door': maxDoor,
        'quick': quick ? 1 : 0,
        'tubes_per_door': tubesPerDoor,
        'wall_last': wallLast ? 1 : 0,
        'quick_tube': quickTube,
        'quick_wall': quickWall ? 1 : 0,
        'alternate': alternate ? 1 : 0,
        'odd_tubes': oddTubes ? 1 : 0,
        'note': note,
        'cur_door': curDoor,
        'cur_slot': curSlot,
        'door_tubes':
            jsonEncode(doorTubes.map((k, v) => MapEntry(k.toString(), v))),
        'finished': finished ? 1 : 0,
      };

  factory Survey.fromMap(Map<String, Object?> m) => Survey(
        id: m['id'] as int,
        created: DateTime.fromMillisecondsSinceEpoch(m['created_ts'] as int),
        reformer: m['reformer'] as int,
        chamber: m['chamber'] as int,
        startDoor: m['start_door'] as int,
        ascending: (m['ascending'] as int) == 1,
        maxDoor: m['max_door'] as int,
        quick: (m['quick'] as int) == 1,
        tubesPerDoor: m['tubes_per_door'] as int,
        wallLast: (m['wall_last'] as int) == 1,
        quickTube: m['quick_tube'] as int,
        quickWall: (m['quick_wall'] as int) == 1,
        alternate: ((m['alternate'] ?? 0) as int) == 1,
        oddTubes: ((m['odd_tubes'] ?? 1) as int) == 1,
        note: m['note'] as String,
        curDoor: m['cur_door'] as int,
        curSlot: m['cur_slot'] as int,
        doorTubes: (jsonDecode(m['door_tubes'] as String) as Map<String, dynamic>)
            .map((k, v) => MapEntry(int.parse(k), v as int)),
        finished: (m['finished'] as int) == 1,
      );
}

class SurveyReading {
  final int? id;
  final int surveyId;
  final DateTime time;
  final double tempC;
  final int door;
  final int tube; // 0 = wall
  final String source;

  const SurveyReading({
    this.id,
    required this.surveyId,
    required this.time,
    required this.tempC,
    required this.door,
    required this.tube,
    required this.source,
  });

  SurveyReading withId(int newId) => SurveyReading(
        id: newId,
        surveyId: surveyId,
        time: time,
        tempC: tempC,
        door: door,
        tube: tube,
        source: source,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'survey_id': surveyId,
        'ts': time.millisecondsSinceEpoch,
        'temp_c': tempC,
        'door': door,
        'tube': tube,
        'source': source,
      };

  factory SurveyReading.fromMap(Map<String, Object?> m) => SurveyReading(
        id: m['id'] as int,
        surveyId: m['survey_id'] as int,
        time: DateTime.fromMillisecondsSinceEpoch(m['ts'] as int),
        tempC: (m['temp_c'] as num).toDouble(),
        door: m['door'] as int,
        tube: m['tube'] as int,
        source: m['source'] as String,
      );
}
