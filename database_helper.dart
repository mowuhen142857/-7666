import 'dart:convert';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/vocab_item.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('gaokao_vocab_sprint.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    return await openDatabase(path, version: 1, onCreate: _createDB);
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE vocab (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        num TEXT NOT NULL,
        word TEXT NOT NULL,
        pos_meaning TEXT NOT NULL,
        irregular TEXT NOT NULL,
        derivations TEXT NOT NULL,
        collocations TEXT NOT NULL,
        base_weight REAL NOT NULL,
        difficulty REAL NOT NULL,
        tier_note TEXT NOT NULL,
        import_batch TEXT NOT NULL,
        correct_count INTEGER NOT NULL DEFAULT 0,
        wrong_count INTEGER NOT NULL DEFAULT 0,
        last_seen_at INTEGER,
        manual_mult REAL NOT NULL DEFAULT 1.0
      )
    ''');
  }

  Future<List<VocabItem>> getAllVocab() async {
    final db = await instance.database;
    final maps = await db.query('vocab', orderBy: 'id ASC');
    return maps.map((m) => VocabItem.fromJson(m)).toList();
  }

  Future<int> insertVocab(VocabItem item) async {
    final db = await instance.database;
    return await db.insert('vocab', item.toMap());
  }

  Future<int> updateVocab(VocabItem item) async {
    final db = await instance.database;
    return await db.update('vocab', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
  }

  Future<({List<VocabItem> autoAdded, List<CrossFormConflict> conflicts})> importJsonList(
      List<VocabItem> incomingList) async {
    final existingList = await getAllVocab();
    final List<VocabItem> autoAdded = [];
    final List<CrossFormConflict> conflicts = [];

    for (final inc in incomingList) {
      final wLower = inc.word.toLowerCase();
      CrossFormConflict? foundConflict;
      for (final ex in existingList) {
        if (ex.word.toLowerCase() == wLower) {
          foundConflict = CrossFormConflict(incoming: inc, existingParent: ex, isExactSameWord: true);
          break;
        }
        final blob = '${ex.irregular} ${ex.derivations} ${ex.collocations}'.toLowerCase();
        final regex = RegExp(r'\b' + RegExp.escape(wLower) + r'\b');
        if (regex.hasMatch(blob)) {
          foundConflict = CrossFormConflict(incoming: inc, existingParent: ex, isExactSameWord: false);
          break;
        }
      }
      if (foundConflict != null) {
        conflicts.add(foundConflict);
      } else {
        final newId = await insertVocab(inc);
        inc.id = newId;
        existingList.add(inc);
        autoAdded.add(inc);
      }
    }
    return (autoAdded: autoAdded, conflicts: conflicts);
  }

  Future<void> mergeIntoParent(VocabItem parent, VocabItem incoming) async {
    String mergedColloc = parent.collocations;
    if (incoming.collocations.isNotEmpty && !mergedColloc.contains(incoming.collocations)) {
      mergedColloc = mergedColloc.isEmpty ? incoming.collocations : '$mergedColloc；${incoming.collocations}';
    }
    String mergedDeriv = parent.derivations;
    if (parent.word.toLowerCase() != incoming.word.toLowerCase() &&
        !mergedDeriv.toLowerCase().contains(incoming.word.toLowerCase())) {
      final appendStr = '${incoming.word} ${incoming.posMeaning}';
      mergedDeriv = mergedDeriv.isEmpty ? appendStr : '$mergedDeriv；$appendStr';
    }
    final updated = VocabItem(
      id: parent.id,
      num: parent.num,
      word: parent.word,
      posMeaning: parent.posMeaning,
      irregular: parent.irregular,
      derivations: mergedDeriv,
      collocations: mergedColloc,
      baseWeight: parent.baseWeight,
      difficulty: parent.difficulty,
      tierNote: parent.tierNote,
      importBatch: parent.importBatch,
      correctCount: parent.correctCount,
      wrongCount: parent.wrongCount,
      lastSeenAt: parent.lastSeenAt,
      manualMult: parent.manualMult,
    );
    await updateVocab(updated);
  }

  Future<String> exportFullBackupJson() async {
    final list = await getAllVocab();
    return const JsonEncoder.withIndent('  ').convert(list.map((e) => e.toMap()).toList());
  }
}
