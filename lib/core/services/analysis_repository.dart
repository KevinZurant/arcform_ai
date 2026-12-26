import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/shot_analysis.dart';

/// Persists analyzed shooting sessions in local SQLite (`arcform.db`).
/// Gracefully falls back to an in-memory cache if SQLite is unavailable
/// (e.g., headless tests or desktop hosts without sqflite_common_ffi).
class AnalysisRepository {
  Database? _db;
  bool _useMemoryOnly = false;
  final List<ShotAnalysis> _memoryCache = [];

  static const _tableName = 'shot_analyses';

  Future<void> init() async {
    if (_db != null || _useMemoryOnly) return;
    if (kIsWeb) {
      _useMemoryOnly = true;
      return;
    }
    try {
      final dbPath = await getDatabasesPath();
      final fullPath = p.join(dbPath, 'arcform.db');
      _db = await openDatabase(
        fullPath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE $_tableName (
              id TEXT PRIMARY KEY,
              created_at TEXT NOT NULL,
              payload TEXT NOT NULL
            )
          ''');
        },
      );
    } catch (e) {
      debugPrint('AnalysisRepository falling back to in-memory storage: $e');
      _useMemoryOnly = true;
    }
  }

  Future<List<ShotAnalysis>> getAll() async {
    await init();
    if (_useMemoryOnly || _db == null) {
      final list = List<ShotAnalysis>.from(_memoryCache);
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    }

    final rows = await _db!.query(
      _tableName,
      orderBy: 'created_at DESC',
    );
    final results = <ShotAnalysis>[];
    for (final row in rows) {
      try {
        final json = jsonDecode(row['payload'] as String) as Map<String, dynamic>;
        results.add(ShotAnalysis.fromJson(json));
      } catch (e) {
        debugPrint('Skipping corrupted analysis row ${row['id']}: $e');
      }
    }
    return results;
  }

  Future<ShotAnalysis?> getById(String id) async {
    await init();
    if (_useMemoryOnly || _db == null) {
      return _memoryCache.where((item) => item.id == id).firstOrNull;
    }

    final rows = await _db!.query(
      _tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final json = jsonDecode(rows.first['payload'] as String) as Map<String, dynamic>;
    return ShotAnalysis.fromJson(json);
  }

  Future<void> save(ShotAnalysis analysis) async {
    await init();
    if (_useMemoryOnly || _db == null) {
      _memoryCache.removeWhere((item) => item.id == analysis.id);
      _memoryCache.insert(0, analysis);
      return;
    }

    await _db!.insert(
      _tableName,
      {
        'id': analysis.id,
        'created_at': analysis.createdAt.toIso8601String(),
        'payload': jsonEncode(analysis.toJson()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteById(String id) async {
    await init();
    if (_useMemoryOnly || _db == null) {
      _memoryCache.removeWhere((item) => item.id == id);
      return;
    }

    await _db!.delete(_tableName, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearAll() async {
    await init();
    _memoryCache.clear();
    if (_useMemoryOnly || _db == null) return;
    await _db!.delete(_tableName);
  }
}
