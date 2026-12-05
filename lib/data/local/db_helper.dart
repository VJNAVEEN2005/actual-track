import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DbHelper {
  static final DbHelper instance = DbHelper._init();
  static Database? _database;

  DbHelper._init();

  static void initializeFfi() {
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('actual_expense_tracker.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    String dbPath;
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      final appDocDir = await getApplicationSupportDirectory();
      dbPath = join(appDocDir.path, filePath);
    } else {
      final defaultDatabasesPath = await getDatabasesPath();
      dbPath = join(defaultDatabasesPath, filePath);
    }

    final db = await openDatabase(
      dbPath,
      version: 5,
      onCreate: _createDB,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 3) {
          await db.execute('DROP TABLE IF EXISTS schedules');
          await db.execute('DROP TABLE IF EXISTS transactions');
          await db.execute('DROP TABLE IF EXISTS categories');
          await db.execute('DROP TABLE IF EXISTS accounts');
          await _createDB(db, newVersion);
        } else {
          if (oldVersion < 4) {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS app_settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
              )
            ''');
          }
          if (oldVersion < 5) {
            await _upgradeToVersion5(db);
          }
        }
      },
    );

    await _ensureTables(db);
    return db;
  }

  Future<void> _upgradeToVersion5(Database db) async {
    try {
      await db.execute('ALTER TABLE accounts ADD COLUMN updatedAt TEXT');
    } catch (_) {}
    try {
      await db.execute('ALTER TABLE categories ADD COLUMN updatedAt TEXT');
    } catch (_) {}
    try {
      await db.execute('ALTER TABLE transactions ADD COLUMN updatedAt TEXT');
    } catch (_) {}
    try {
      await db.execute('ALTER TABLE schedules ADD COLUMN updatedAt TEXT');
    } catch (_) {}

    await _createSyncTables(db);
  }

  Future<void> _createSyncTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_tombstones (
        id TEXT NOT NULL,
        entityType TEXT NOT NULL,
        deletedAt TEXT NOT NULL,
        PRIMARY KEY (id, entityType)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_history (
        id TEXT PRIMARY KEY,
        timestamp TEXT NOT NULL,
        peerDeviceName TEXT NOT NULL,
        peerDeviceId TEXT NOT NULL,
        direction TEXT NOT NULL,
        accountsSynced INTEGER NOT NULL,
        categoriesSynced INTEGER NOT NULL,
        transactionsSynced INTEGER NOT NULL,
        schedulesSynced INTEGER NOT NULL,
        deletedItemsSynced INTEGER NOT NULL,
        status TEXT NOT NULL,
        summary TEXT NOT NULL
      )
    ''');
  }

  Future<void> _ensureTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await _createSyncTables(db);
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        balance REAL NOT NULL,
        colorValue INTEGER NOT NULL,
        iconCode INTEGER NOT NULL,
        isOffBudget INTEGER NOT NULL,
        updatedAt TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY,
        groupName TEXT NOT NULL,
        name TEXT NOT NULL,
        budgeted REAL NOT NULL,
        spent REAL NOT NULL,
        colorValue INTEGER NOT NULL,
        iconCode INTEGER NOT NULL,
        updatedAt TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS transactions (
        id TEXT PRIMARY KEY,
        date TEXT NOT NULL,
        payee TEXT NOT NULL,
        amount REAL NOT NULL,
        accountId TEXT NOT NULL,
        categoryId TEXT,
        notes TEXT,
        isIncome INTEGER NOT NULL,
        isCleared INTEGER NOT NULL DEFAULT 1,
        updatedAt TEXT,
        FOREIGN KEY (accountId) REFERENCES accounts (id) ON DELETE CASCADE,
        FOREIGN KEY (categoryId) REFERENCES categories (id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS schedules (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        amount REAL NOT NULL,
        accountId TEXT NOT NULL,
        categoryId TEXT,
        nextDate TEXT NOT NULL,
        frequency TEXT NOT NULL,
        isIncome INTEGER NOT NULL,
        isPaid INTEGER NOT NULL DEFAULT 0,
        updatedAt TEXT,
        FOREIGN KEY (accountId) REFERENCES accounts (id) ON DELETE CASCADE,
        FOREIGN KEY (categoryId) REFERENCES categories (id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await _createSyncTables(db);
  }

  Future<String?> getSetting(String key) async {
    final db = await database;
    final res = await db.query('app_settings', where: 'key = ?', whereArgs: [key]);
    if (res.isNotEmpty) {
      return res.first['value'] as String?;
    }
    return null;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Settings that hold user data (goals, rewards, reminders) and travel with
  /// backups. Old backups without them leave the current values alone.
  static const backedUpSettings = ['savings_goals', 'sikka_rewards', 'subscriptions', 'sms_imported'];

  Future<dynamic> getJson(String key) async {
    final raw = await getSetting(key);
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> setJson(String key, Object value) => setSetting(key, jsonEncode(value));

  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
