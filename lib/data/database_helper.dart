import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  DatabaseHelper({this.dbPathOverride});

  final String? dbPathOverride;
  Database? _database;
  Future<Database>? _openFuture;

  static const int _schemaVersion = 1;

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) {
      return _database!;
    }
    _openFuture ??= _open();
    try {
      _database = await _openFuture!;
      return _database!;
    } catch (_) {
      _openFuture = null;
      rethrow;
    }
  }

  Future<Database> _open() async {
    final path = dbPathOverride ??
        p.join(await getDatabasesPath(), 'my_library.db');
    return openDatabase(
      path,
      version: _schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE books (
            id TEXT PRIMARY KEY,
            file_path TEXT NOT NULL UNIQUE,
            file_format TEXT NOT NULL,
            file_size INTEGER NOT NULL,
            title TEXT NOT NULL,
            author TEXT,
            publisher TEXT,
            release_year INTEGER,
            synopsis TEXT,
            genres TEXT DEFAULT '[]',
            isbn TEXT,
            page_count INTEGER DEFAULT 0,
            current_page INTEGER DEFAULT 0,
            cover_image_path TEXT,
            is_custom_cover INTEGER DEFAULT 0,
            reading_direction TEXT DEFAULT 'ltr',
            locked_fields TEXT DEFAULT '[]',
            last_read_at DATETIME,
            created_at DATETIME DEFAULT CURRENT_TIMESTAMP
          )
        ''');

        await db.execute('''
          CREATE TABLE bookmarks (
            id TEXT PRIMARY KEY,
            book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            page_number INTEGER NOT NULL,
            note TEXT,
            created_at DATETIME DEFAULT CURRENT_TIMESTAMP
          )
        ''');

        await db.execute('''
          CREATE TABLE scan_folders (
            path TEXT PRIMARY KEY,
            added_at DATETIME DEFAULT CURRENT_TIMESTAMP
          )
        ''');

        await db.execute('''
          CREATE TABLE settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');

        await db.execute(
          'CREATE INDEX idx_books_title ON books(title COLLATE NOCASE)',
        );
        await db.execute(
          'CREATE INDEX idx_bookmarks_book ON bookmarks(book_id, page_number)',
        );
      },
    );
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}

