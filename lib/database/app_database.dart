import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'tables.dart';

part 'app_database.g.dart';

/// База данных SQLite через Drift.
/// Версия 1 — таблица tasks без поля priority.
/// Версия 2 — добавлено поле priority, у старых задач оно = 'medium'.
@DriftDatabase(tables: [Users, Projects, ProjectMembers, Tasks, Comments, Attachments, TaskHistory])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// База в файле taskflow.sqlite на устройстве
  factory AppDatabase.open() => AppDatabase(driftDatabase(name: 'taskflow'));

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            // Добавляем колонку, существующие строки получают значение по умолчанию
            await m.addColumn(tasks, tasks.priority);
            await customStatement("UPDATE tasks SET priority = 'medium' WHERE priority IS NULL");
          }
        },
        beforeOpen: (details) async {
          // В SQLite внешние ключи выключены по умолчанию — включаем
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}
