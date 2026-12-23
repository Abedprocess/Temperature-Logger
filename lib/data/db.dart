import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/survey.dart';

class AppDb {
  Database? _db;

  Future<Database> get database async => _db ??= await _open();

  Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'reformer_logger.db');
    return openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE surveys(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            created_ts INTEGER NOT NULL,
            reformer INTEGER NOT NULL,
            chamber INTEGER NOT NULL,
            start_door INTEGER NOT NULL,
            ascending INTEGER NOT NULL,
            max_door INTEGER NOT NULL,
            quick INTEGER NOT NULL,
            tubes_per_door INTEGER NOT NULL,
            wall_last INTEGER NOT NULL,
            quick_tube INTEGER NOT NULL,
            quick_wall INTEGER NOT NULL,
            alternate INTEGER NOT NULL DEFAULT 0,
            odd_tubes INTEGER NOT NULL DEFAULT 1,
            note TEXT NOT NULL,
            cur_door INTEGER NOT NULL,
            cur_slot INTEGER NOT NULL,
            door_tubes TEXT NOT NULL,
            finished INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE readings(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            survey_id INTEGER NOT NULL,
            ts INTEGER NOT NULL,
            temp_c REAL NOT NULL,
            door INTEGER NOT NULL,
            tube INTEGER NOT NULL,
            source TEXT NOT NULL
          )''');
        await db.execute('CREATE INDEX idx_readings_survey ON readings(survey_id)');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
              'ALTER TABLE surveys ADD COLUMN alternate INTEGER NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE surveys ADD COLUMN odd_tubes INTEGER NOT NULL DEFAULT 1');
        }
      },
    );
  }

  Future<int> insertSurvey(Survey s) async {
    final db = await database;
    return db.insert('surveys', s.toMap()..remove('id'));
  }

  Future<void> updateSurvey(Survey s) async {
    final db = await database;
    await db.update('surveys', s.toMap()..remove('id'),
        where: 'id = ?', whereArgs: [s.id]);
  }

  Future<List<Survey>> surveys() async {
    final db = await database;
    final rows = await db.query('surveys', orderBy: 'created_ts DESC');
    return rows.map(Survey.fromMap).toList();
  }

  Future<Survey?> activeSurvey() async {
    final db = await database;
    final rows = await db.query('surveys',
        where: 'finished = 0', orderBy: 'created_ts DESC', limit: 1);
    return rows.isEmpty ? null : Survey.fromMap(rows.first);
  }

  Future<void> deleteSurvey(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('readings', where: 'survey_id = ?', whereArgs: [id]);
      await txn.delete('surveys', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> deleteAllSurveys() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('readings');
      await txn.delete('surveys');
    });
  }

  Future<Map<int, int>> counts() async {
    final db = await database;
    final rows = await db
        .rawQuery('SELECT survey_id, COUNT(*) AS c FROM readings GROUP BY survey_id');
    return {for (final r in rows) r['survey_id'] as int: r['c'] as int};
  }

  Future<int> insertReading(SurveyReading r) async {
    final db = await database;
    return db.insert('readings', r.toMap()..remove('id'));
  }

  Future<void> deleteReadingAt(int surveyId, int door, int tube) async {
    final db = await database;
    await db.delete('readings',
        where: 'survey_id = ? AND door = ? AND tube = ?',
        whereArgs: [surveyId, door, tube]);
  }

  Future<void> deleteReading(int id) async {
    final db = await database;
    await db.delete('readings', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<SurveyReading>> readingsOf(int surveyId) async {
    final db = await database;
    final rows = await db.query('readings',
        where: 'survey_id = ?', whereArgs: [surveyId], orderBy: 'ts ASC');
    return rows.map(SurveyReading.fromMap).toList();
  }
}
