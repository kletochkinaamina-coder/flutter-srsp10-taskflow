import 'dart:math';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../models/models.dart';

/// Статистика (чистые SQL-запросы к SQLite) и тест производительности
class StatsRepository {
  StatsRepository(this.db);

  final AppDatabase db;

  static const _alive = 'deleted_at IS NULL';

  Future<DashboardStats> load() async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000; // drift хранит даты в секундах

    final totals = await db.customSelect(
      'SELECT '
      '(SELECT COUNT(*) FROM projects) AS projects, '
      '(SELECT COUNT(*) FROM tasks WHERE $_alive) AS tasks, '
      "(SELECT COUNT(*) FROM tasks WHERE $_alive AND status = 'done') AS done, "
      "(SELECT COUNT(*) FROM tasks WHERE $_alive AND status IN ('todo','inProgress')) AS not_done, "
      "(SELECT COUNT(*) FROM tasks WHERE $_alive AND status IN ('todo','inProgress') "
      'AND deadline IS NOT NULL AND deadline < ?) AS overdue',
      variables: [Variable.withInt(now)],
    ).getSingle();

    final prio = await db
        .customSelect('SELECT priority, COUNT(*) AS c FROM tasks WHERE $_alive GROUP BY priority')
        .get();

    final byUser = await db
        .customSelect('SELECT u.name AS name, COUNT(t.id) AS c FROM users u '
            'JOIN tasks t ON t.assignee_id = u.id AND t.deleted_at IS NULL '
            'GROUP BY u.id ORDER BY c DESC, u.name LIMIT 50')
        .get();

    final progress = await db
        .customSelect('SELECT p.name AS name, '
            "CAST(COALESCE(100.0 * SUM(CASE WHEN t.status = 'done' THEN 1 ELSE 0 END) / NULLIF(COUNT(t.id), 0), 0) AS REAL) AS pct "
            'FROM projects p LEFT JOIN tasks t ON t.project_id = p.id AND t.deleted_at IS NULL '
            'GROUP BY p.id ORDER BY p.name LIMIT 100')
        .get();

    return DashboardStats(
      projects: totals.read<int>('projects'),
      tasks: totals.read<int>('tasks'),
      done: totals.read<int>('done'),
      notDone: totals.read<int>('not_done'),
      overdue: totals.read<int>('overdue'),
      byPriority: {for (final r in prio) r.read<String>('priority'): r.read<int>('c')},
      byAssignee: [for (final r in byUser) (r.read<String>('name'), r.read<int>('c'))],
      projectProgress: [for (final r in progress) (r.read<String>('name'), r.read<double>('pct'))],
    );
  }

  /// Подписка: статистика пересчитывается при любом изменении таблиц
  Stream<DashboardStats> watch() async* {
    yield await load();
    await for (final _ in db.tableUpdates(
        TableUpdateQuery.onAllTables([db.tasks, db.projects, db.users, db.projectMembers]))) {
      yield await load();
    }
  }

  // ---------------- Производительность (4.4) ----------------

  /// Генерация тестовых данных: 1000 пользователей, 100 проектов, 10 000 задач
  Future<void> seedLarge({int users = 1000, int projects = 100, int tasks = 10000}) async {
    final rnd = Random(42);
    final now = DateTime.now();
    const statuses = ['todo', 'inProgress', 'done', 'cancelled'];
    const priorities = ['low', 'medium', 'high', 'critical'];
    const words = ['отчёт', 'дизайн', 'API', 'тесты', 'релиз', 'баг', 'база', 'экран', 'анализ', 'документация'];
    final stamp = now.millisecondsSinceEpoch;

    await db.transaction(() async {
      final userIds = <int>[];
      for (var i = 0; i < users; i++) {
        userIds.add(await db.into(db.users).insert(UsersCompanion.insert(
              name: 'User $i',
              email: 'user$i.$stamp@test.kz',
              registeredAt: now.subtract(Duration(days: rnd.nextInt(365))),
            )));
      }
      final projectMembers = <int, List<int>>{};
      for (var p = 0; p < projects; p++) {
        final pid = await db.into(db.projects).insert(ProjectsCompanion.insert(
              name: 'Проект $p',
              description: Value('Тестовый проект №$p'),
              createdAt: now.subtract(Duration(days: rnd.nextInt(100))),
            ));
        final members = <int>{};
        while (members.length < 10) {
          members.add(userIds[rnd.nextInt(userIds.length)]);
        }
        projectMembers[pid] = members.toList();
        await db.batch((b) {
          var first = true;
          for (final u in members) {
            b.insert(db.projectMembers,
                ProjectMembersCompanion.insert(projectId: pid, userId: u, role: Value(first ? 'owner' : 'member')));
            first = false;
          }
        });
      }
      final pids = projectMembers.keys.toList();
      await db.batch((b) {
        for (var i = 0; i < tasks; i++) {
          final pid = pids[rnd.nextInt(pids.length)];
          final members = projectMembers[pid]!;
          final created = now.subtract(Duration(minutes: rnd.nextInt(60 * 24 * 90)));
          b.insert(
            db.tasks,
            TasksCompanion.insert(
              title: 'Задача $i: ${words[rnd.nextInt(words.length)]}',
              description: Value('Описание ${words[rnd.nextInt(words.length)]} $i'),
              projectId: pid,
              assigneeId: Value(members[rnd.nextInt(members.length)]),
              priority: Value(priorities[rnd.nextInt(4)]),
              status: Value(statuses[rnd.nextInt(4)]),
              deadline: Value(created.add(Duration(days: rnd.nextInt(60)))),
              createdAt: created,
              updatedAt: created,
            ),
          );
        }
      });
    });
  }

  static const _indexes = {
    'idx_tasks_project': 'tasks (project_id)',
    'idx_tasks_assignee': 'tasks (assignee_id)',
    'idx_tasks_status': 'tasks (status)',
    'idx_tasks_deadline': 'tasks (deadline)',
    'idx_tasks_created': 'tasks (created_at)',
    'idx_tasks_deleted': 'tasks (deleted_at)',
  };

  static const _benchQueries = {
    'Фильтр по исполнителю':
        'SELECT * FROM tasks WHERE assignee_id = 15 AND deleted_at IS NULL ORDER BY created_at DESC LIMIT 20',
    'Фильтр по статусу + сортировка по дедлайну':
        "SELECT * FROM tasks WHERE status = 'todo' AND deleted_at IS NULL ORDER BY deadline LIMIT 20",
    'Задачи проекта': 'SELECT * FROM tasks WHERE project_id = 7 AND deleted_at IS NULL',
    'Поиск LIKE': "SELECT * FROM tasks WHERE title LIKE '%релиз%' AND deleted_at IS NULL LIMIT 20",
  };

  Future<int> _measure(String sql, int repeat) async {
    final sw = Stopwatch()..start();
    for (var i = 0; i < repeat; i++) {
      await db.customSelect(sql).get();
    }
    return sw.elapsedMicroseconds ~/ repeat;
  }

  /// Сравнение скорости запросов с индексами и без них (микросекунды)
  Future<List<(String, int, int)>> benchmark({int repeat = 20}) async {
    final withIdx = <String, int>{};
    for (final e in _benchQueries.entries) {
      withIdx[e.key] = await _measure(e.value, repeat);
    }
    for (final name in _indexes.keys) {
      await db.customStatement('DROP INDEX IF EXISTS $name');
    }
    final noIdx = <String, int>{};
    try {
      for (final e in _benchQueries.entries) {
        noIdx[e.key] = await _measure(e.value, repeat);
      }
    } finally {
      for (final e in _indexes.entries) {
        await db.customStatement('CREATE INDEX IF NOT EXISTS ${e.key} ON ${e.value}');
      }
    }
    return [for (final k in _benchQueries.keys) (k, withIdx[k]!, noIdx[k]!)];
  }
}
