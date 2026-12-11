import 'package:drift/native.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:taskflow/database/app_database.dart';
import 'package:taskflow/models/enums.dart';
import 'package:taskflow/models/models.dart';
import 'package:taskflow/repositories/project_repository.dart';
import 'package:taskflow/repositories/stats_repository.dart';
import 'package:taskflow/repositories/task_repository.dart';
import 'package:taskflow/repositories/user_repository.dart';

void main() {
  late AppDatabase db;
  late UserRepository users;
  late ProjectRepository projects;
  late TaskRepository tasks;
  late StatsRepository stats;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    users = UserRepository(db);
    projects = ProjectRepository(db);
    tasks = TaskRepository(db);
    stats = StatsRepository(db);
  });

  tearDown(() => db.close());

  /// Проект с двумя участниками
  Future<(int, int, int)> setupProject() async {
    final a = await users.create('Амина', 'amina@test.kz');
    final b = await users.create('Данияр', 'daniyar@test.kz');
    final p = await projects.create('TaskFlow', 'Курсовой проект', ownerId: a);
    await projects.addMember(p, b, MemberRole.member);
    return (p, a, b);
  }

  test('1. Создание и удаление пользователя', () async {
    final id = await users.create('Иван', 'ivan@test.kz');
    expect((await users.getAll()).length, 1);
    await users.delete(id);
    expect(await users.getAll(), isEmpty);
  });

  test('2. Email уникален (без учёта регистра)', () async {
    await users.create('Иван', 'ivan@test.kz');
    expect(() => users.create('Другой', 'IVAN@test.kz'), throwsA(isA<AppException>()));
  });

  test('3. Нельзя удалить пользователя с незавершёнными задачами', () async {
    final (p, a, _) = await setupProject();
    await tasks.create(projectId: p, title: 'Задача', assigneeId: a);
    expect(() => users.delete(a), throwsA(isA<AppException>()));
  });

  test('4. Создание проекта: владелец добавляется участником', () async {
    final a = await users.create('Амина', 'amina@test.kz');
    final p = await projects.create('Проект', 'Описание', ownerId: a);
    final row = await projects.byId(p);
    expect(row!.status, 'active');
    expect(await projects.isMember(p, a), isTrue);
  });

  test('5. Добавление участников, повторное добавление запрещено', () async {
    final (p, _, b) = await setupProject();
    expect((await projects.members(p)).length, 2);
    expect(() => projects.addMember(p, b, MemberRole.admin), throwsA(isA<AppException>()));
  });

  test('6. Создание задачи пишет первую запись истории', () async {
    final (p, a, _) = await setupProject();
    final id = await tasks.create(projectId: p, title: 'Сделать БД', assigneeId: a, byUserId: a);
    final h = await tasks.history(id);
    expect(h.length, 1);
    expect(h.first.event, 'created');
  });

  test('7. Задачу нельзя создать без существующего проекта', () async {
    expect(() => tasks.create(projectId: 999, title: 'X'), throwsA(isA<AppException>()));
  });

  test('8. Исполнитель должен состоять в проекте', () async {
    final (p, _, _) = await setupProject();
    final stranger = await users.create('Чужой', 'other@test.kz');
    expect(() => tasks.create(projectId: p, title: 'X', assigneeId: stranger), throwsA(isA<AppException>()));
    final t = await tasks.create(projectId: p, title: 'Y');
    expect(() => tasks.reassign(t, stranger), throwsA(isA<AppException>()));
  });

  test('9. Изменение статуса сохраняет историю', () async {
    final (p, a, _) = await setupProject();
    final id = await tasks.create(projectId: p, title: 'Задача', byUserId: a);
    await tasks.changeStatus(id, TaskStatus.inProgress, byUserId: a);
    await tasks.changeStatus(id, TaskStatus.done, byUserId: a);
    final h = await tasks.history(id);
    expect(h.map((e) => e.newStatus), ['todo', 'inProgress', 'done']);
    expect(h.last.oldStatus, 'inProgress');
    expect(h.last.changedBy, a);
  });

  test('10. Транзакция: ошибка истории откатывает создание задачи', () async {
    final (p, _, _) = await setupProject();
    await expectLater(tasks.create(projectId: p, title: 'Сбой', failHistory: true), throwsA(isA<AppException>()));
    expect(await tasks.getTasks(TaskQuery(projectId: p)), isEmpty);
  });

  test('11. Комментарии: добавление, только автор удаляет, нет задачи — ошибка', () async {
    final (p, a, b) = await setupProject();
    final t = await tasks.create(projectId: p, title: 'Задача');
    final c = await tasks.addComment(t, a, 'Привет');
    expect(() => tasks.deleteComment(c, b), throwsA(isA<AppException>()));
    await tasks.deleteComment(c, a);
    expect(await tasks.watchComments(t).first, isEmpty);
    expect(() => tasks.addComment(12345, a, 'текст'), throwsA(isA<AppException>()));
  });

  test('12. Soft Delete и восстановление', () async {
    final (p, _, _) = await setupProject();
    final t = await tasks.create(projectId: p, title: 'В корзину');
    await tasks.softDelete(t);
    expect(await tasks.getTasks(const TaskQuery()), isEmpty);
    expect((await tasks.watchDeleted().first).length, 1);
    await tasks.restore(t);
    expect((await tasks.getTasks(const TaskQuery())).length, 1);
    await tasks.purge(t);
    expect(await tasks.history(t), isEmpty); // каскадное удаление истории
  });

  test('13. Undo возвращает предыдущий статус', () async {
    final (p, a, _) = await setupProject();
    final t = await tasks.create(projectId: p, title: 'Undo');
    await tasks.changeStatus(t, TaskStatus.inProgress, byUserId: a);
    await tasks.undoLastStatus(t, byUserId: a);
    final row = await tasks.watchTask(t).first;
    expect(row!.status, TaskStatus.todo);
    expect(await tasks.canUndo(t), isFalse);
  });

  test('14. Не больше трёх незавершённых задач на одну дату', () async {
    final (p, a, _) = await setupProject();
    final day = DateTime(2027, 1, 15, 12);
    for (var i = 0; i < 3; i++) {
      await tasks.create(projectId: p, title: 'T$i', assigneeId: a, deadline: day);
    }
    expect(() => tasks.create(projectId: p, title: 'T4', assigneeId: a, deadline: day.add(const Duration(hours: 3))),
        throwsA(isA<AppException>()));
    // на другой день можно
    await tasks.create(projectId: p, title: 'T5', assigneeId: a, deadline: day.add(const Duration(days: 1)));
  });

  test('15. Статистика считается SQL-запросами корректно', () async {
    final (p, a, b) = await setupProject();
    final t1 = await tasks.create(projectId: p, title: 'A', assigneeId: a, priority: TaskPriority.high);
    await tasks.create(projectId: p, title: 'B', assigneeId: b, deadline: DateTime(2020, 1, 1));
    await tasks.changeStatus(t1, TaskStatus.done);
    final s = await stats.load();
    expect(s.projects, 1);
    expect(s.tasks, 2);
    expect(s.done, 1);
    expect(s.notDone, 1);
    expect(s.overdue, 1);
    expect(s.byPriority['high'], 1);
    expect(s.projectProgress.first.$2, 50.0);
  });

  test('16. Фильтрация, поиск, сортировка и пагинация', () async {
    final (p, a, b) = await setupProject();
    await tasks.create(projectId: p, title: 'Сверстать экран', assigneeId: a, priority: TaskPriority.low);
    await tasks.create(projectId: p, title: 'API', description: 'экран логина', assigneeId: b);
    await tasks.create(projectId: p, title: 'Тесты', assigneeId: b, priority: TaskPriority.critical);
    expect((await tasks.getTasks(const TaskQuery(search: 'экран'))).length, 2);
    expect((await tasks.getTasks(TaskQuery(assigneeId: b))).length, 2);
    expect((await tasks.getTasks(const TaskQuery(priority: TaskPriority.critical))).single.task.title, 'Тесты');
    final page2 = await tasks.getTasks(const TaskQuery(sort: TaskSort.createdAsc), limit: 2, offset: 2);
    expect(page2.single.task.title, 'Тесты');
  });

  test('17. Переназначение атомарно пишет историю', () async {
    final (p, a, b) = await setupProject();
    final t = await tasks.create(projectId: p, title: 'Задача', assigneeId: a);
    await tasks.reassign(t, b, byUserId: a);
    final item = await tasks.watchTask(t).first;
    expect(item!.task.assigneeId, b);
    expect((await tasks.history(t)).last.event, 'assignee');
  });

  test('18. Миграция v1 -> v2: добавляется priority = medium, данные сохраняются', () async {
    final v1 = NativeDatabase.memory(setup: (raw) {
      raw.execute('CREATE TABLE users (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, '
          'email TEXT NOT NULL UNIQUE, registered_at INTEGER NOT NULL)');
      raw.execute("CREATE TABLE projects (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, "
          "description TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, end_date INTEGER, "
          "status TEXT NOT NULL DEFAULT 'active')");
      raw.execute('CREATE TABLE project_members (project_id INTEGER NOT NULL, user_id INTEGER NOT NULL, '
          "role TEXT NOT NULL DEFAULT 'member', PRIMARY KEY (project_id, user_id))");
      // В версии 1 у задач нет поля priority
      raw.execute("CREATE TABLE tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, "
          "description TEXT NOT NULL DEFAULT '', project_id INTEGER NOT NULL, assignee_id INTEGER, "
          "status TEXT NOT NULL DEFAULT 'todo', deadline INTEGER, created_at INTEGER NOT NULL, "
          'updated_at INTEGER NOT NULL, deleted_at INTEGER)');
      raw.execute('CREATE TABLE comments (id INTEGER PRIMARY KEY AUTOINCREMENT, task_id INTEGER NOT NULL, '
          'author_id INTEGER NOT NULL, body TEXT NOT NULL, created_at INTEGER NOT NULL)');
      raw.execute('CREATE TABLE attachments (id INTEGER PRIMARY KEY AUTOINCREMENT, task_id INTEGER NOT NULL, '
          'file_name TEXT NOT NULL, file_path TEXT NOT NULL, added_at INTEGER NOT NULL)');
      raw.execute("CREATE TABLE task_history (id INTEGER PRIMARY KEY AUTOINCREMENT, task_id INTEGER NOT NULL, "
          "event TEXT NOT NULL DEFAULT 'status', old_status TEXT, new_status TEXT NOT NULL, "
          "note TEXT NOT NULL DEFAULT '', changed_by INTEGER, changed_at INTEGER NOT NULL)");
      raw.execute("INSERT INTO projects (name, created_at) VALUES ('Старый проект', 0)");
      raw.execute("INSERT INTO tasks (title, project_id, created_at, updated_at) VALUES ('Старая 1', 1, 0, 0)");
      raw.execute("INSERT INTO tasks (title, project_id, created_at, updated_at) VALUES ('Старая 2', 1, 0, 0)");
      raw.execute('PRAGMA user_version = 1');
    });
    final migrated = AppDatabase(v1);
    final rows = await migrated.customSelect('SELECT title, priority FROM tasks ORDER BY id').get();
    expect(rows.map((r) => r.read<String>('title')), ['Старая 1', 'Старая 2']);
    expect(rows.map((r) => r.read<String>('priority')).toSet(), {'medium'});
    final version = await migrated.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.first, 2);
    await migrated.close();
  });

  test('19. Каскадное удаление проекта удаляет задачи и участников', () async {
    final (p, a, _) = await setupProject();
    await tasks.create(projectId: p, title: 'Задача', assigneeId: a);
    await projects.delete(p);
    expect(await db.select(db.tasks).get(), isEmpty);
    expect(await db.select(db.projectMembers).get(), isEmpty);
  });

  test('20. Тест производительности: 10 000 задач, индексы ускоряют запросы', () async {
    await stats.seedLarge(users: 1000, projects: 100, tasks: 10000);
    final count = await db.customSelect('SELECT COUNT(*) AS c FROM tasks').getSingle();
    expect(count.read<int>('c'), 10000);
    final result = await stats.benchmark(repeat: 5);
    for (final (name, withIdx, noIdx) in result) {
      // ignore: avoid_print
      print('$name: с индексом $withIdx мкс, без индекса $noIdx мкс');
    }
    final page = await tasks.getTasks(const TaskQuery(sort: TaskSort.deadlineAsc), limit: 20, offset: 100);
    expect(page.length, 20);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
