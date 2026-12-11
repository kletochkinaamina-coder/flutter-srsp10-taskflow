import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../models/enums.dart';
import '../models/models.dart';

/// Задачи, история изменений, комментарии, вложения, корзина
class TaskRepository {
  TaskRepository(this.db);

  final AppDatabase db;

  /// Максимум незавершённых задач у исполнителя с одним и тем же дедлайном (день)
  static const maxTasksPerDay = 3;

  // ---------------- Проверки ----------------

  Future<void> _ensureProject(int projectId) async {
    final p = await (db.select(db.projects)..where((p) => p.id.equals(projectId))).getSingleOrNull();
    if (p == null) throw AppException('Задачу нельзя создать без проекта');
  }

  Future<void> _ensureMember(int projectId, int userId) async {
    final m = await (db.select(db.projectMembers)
          ..where((m) => m.projectId.equals(projectId) & m.userId.equals(userId)))
        .getSingleOrNull();
    if (m == null) throw AppException('Исполнитель должен состоять в проекте');
  }

  /// Задание 3: не больше трёх незавершённых задач на один день дедлайна (SQL-запрос)
  Future<void> _ensureDailyLimit(int userId, DateTime? deadline, {int? exceptTaskId}) async {
    if (deadline == null) return;
    final start = DateTime(deadline.year, deadline.month, deadline.day);
    final end = start.add(const Duration(days: 1));
    final row = await db.customSelect(
      "SELECT COUNT(*) AS c FROM tasks WHERE assignee_id = ? AND deleted_at IS NULL "
      "AND status IN ('todo', 'inProgress') AND deadline >= ? AND deadline < ? AND id != ?",
      variables: [
        Variable.withInt(userId),
        Variable.withDateTime(start),
        Variable.withDateTime(end),
        Variable.withInt(exceptTaskId ?? -1),
      ],
      readsFrom: {db.tasks},
    ).getSingle();
    if (row.read<int>('c') >= maxTasksPerDay) {
      throw AppException('У исполнителя уже $maxTasksPerDay незавершённые задачи на эту дату');
    }
  }

  void _validate(String title) {
    if (title.trim().isEmpty) throw AppException('Введите название задачи');
  }

  Future<TaskRow> _task(int id) async {
    final t = await (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (t == null) throw AppException('Задача не найдена');
    return t;
  }

  Future<void> _history(int taskId, String event, String? oldStatus, String newStatus, int? byUser,
      {String note = ''}) {
    return db.into(db.taskHistory).insert(TaskHistoryCompanion.insert(
          taskId: taskId,
          event: Value(event),
          oldStatus: Value(oldStatus),
          newStatus: newStatus,
          note: Value(note),
          changedBy: Value(byUser),
          changedAt: DateTime.now(),
        ));
  }

  // ---------------- CRUD задач ----------------

  /// Создание задачи и первой записи истории — в одной транзакции (4.1).
  /// [failHistory] — только для теста: имитирует ошибку при записи истории.
  Future<int> create({
    required int projectId,
    required String title,
    String description = '',
    int? assigneeId,
    TaskPriority priority = TaskPriority.medium,
    TaskStatus status = TaskStatus.todo,
    DateTime? deadline,
    int? byUserId,
    bool failHistory = false,
  }) async {
    _validate(title);
    return db.transaction(() async {
      await _ensureProject(projectId);
      if (assigneeId != null) {
        await _ensureMember(projectId, assigneeId);
        await _ensureDailyLimit(assigneeId, deadline);
      }
      final now = DateTime.now();
      final id = await db.into(db.tasks).insert(TasksCompanion.insert(
            title: title.trim(),
            description: Value(description.trim()),
            projectId: projectId,
            assigneeId: Value(assigneeId),
            priority: Value(priority.name),
            status: Value(status.name),
            deadline: Value(deadline),
            createdAt: now,
            updatedAt: now,
          ));
      if (failHistory) throw AppException('Ошибка записи истории');
      await _history(id, 'created', null, status.name, byUserId, note: 'Задача создана');
      return id;
    });
  }

  Future<void> update(int id, {required String title, String description = '', TaskPriority? priority, DateTime? deadline}) async {
    _validate(title);
    final t = await _task(id);
    if (t.assigneeId != null && deadline != null) {
      await _ensureDailyLimit(t.assigneeId!, deadline, exceptTaskId: id);
    }
    await (db.update(db.tasks)..where((x) => x.id.equals(id))).write(TasksCompanion(
      title: Value(title.trim()),
      description: Value(description.trim()),
      priority: priority == null ? const Value.absent() : Value(priority.name),
      deadline: Value(deadline),
      updatedAt: Value(DateTime.now()),
    ));
  }

  Future<void> changePriority(int id, TaskPriority priority) async {
    await (db.update(db.tasks)..where((x) => x.id.equals(id)))
        .write(TasksCompanion(priority: Value(priority.name), updatedAt: Value(DateTime.now())));
  }

  /// Изменение статуса + автоматическая запись в историю (атомарно)
  Future<void> changeStatus(int id, TaskStatus status, {int? byUserId}) {
    return db.transaction(() async {
      final t = await _task(id);
      if (t.status == status.name) return;
      await (db.update(db.tasks)..where((x) => x.id.equals(id)))
          .write(TasksCompanion(status: Value(status.name), updatedAt: Value(DateTime.now())));
      await _history(id, 'status', t.status, status.name, byUserId);
    });
  }

  /// Переназначение: проверка участия + смена исполнителя + запись в историю — атомарно
  Future<void> reassign(int id, int? newAssigneeId, {int? byUserId}) {
    return db.transaction(() async {
      final t = await _task(id);
      if (newAssigneeId != null) {
        await _ensureMember(t.projectId, newAssigneeId);
        if (!TaskStatus.parse(t.status).isFinished) {
          await _ensureDailyLimit(newAssigneeId, t.deadline, exceptTaskId: id);
        }
      }
      await (db.update(db.tasks)..where((x) => x.id.equals(id)))
          .write(TasksCompanion(assigneeId: Value(newAssigneeId), updatedAt: Value(DateTime.now())));
      String name = 'не назначен';
      if (newAssigneeId != null) {
        final u = await (db.select(db.users)..where((u) => u.id.equals(newAssigneeId))).getSingle();
        name = u.name;
      }
      await _history(id, 'assignee', t.status, t.status, byUserId, note: 'Исполнитель: $name');
    });
  }

  /// Задание 2: отмена последнего изменения статуса
  Future<bool> canUndo(int id) async => (await _lastStatusChange(id)) != null;

  Future<TaskHistoryRow?> _lastStatusChange(int id) async {
    final last = await (db.select(db.taskHistory)
          ..where((h) => h.taskId.equals(id) & h.event.isIn(const ['status', 'undo']))
          ..orderBy([(h) => OrderingTerm.desc(h.id)])
          ..limit(1))
        .getSingleOrNull();
    if (last == null || last.event != 'status' || last.oldStatus == null) return null;
    return last;
  }

  Future<void> undoLastStatus(int id, {int? byUserId}) {
    return db.transaction(() async {
      final last = await _lastStatusChange(id);
      if (last == null) throw AppException('Нечего отменять');
      await (db.update(db.tasks)..where((x) => x.id.equals(id)))
          .write(TasksCompanion(status: Value(last.oldStatus!), updatedAt: Value(DateTime.now())));
      await _history(id, 'undo', last.newStatus, last.oldStatus!, byUserId, note: 'Отмена изменения');
    });
  }

  // ---------------- Корзина (Soft Delete) ----------------

  Future<void> softDelete(int id) => (db.update(db.tasks)..where((t) => t.id.equals(id)))
      .write(TasksCompanion(deletedAt: Value(DateTime.now())));

  Future<void> restore(int id) => (db.update(db.tasks)..where((t) => t.id.equals(id)))
      .write(const TasksCompanion(deletedAt: Value(null)));

  /// Полное удаление: каскадно удаляются комментарии, вложения, история
  Future<void> purge(int id) => (db.delete(db.tasks)..where((t) => t.id.equals(id))).go();

  // ---------------- Чтение ----------------

  JoinedSelectStatement<HasResultSet, dynamic> _joined() {
    return db.select(db.tasks).join([
      innerJoin(db.projects, db.projects.id.equalsExp(db.tasks.projectId)),
      leftOuterJoin(db.users, db.users.id.equalsExp(db.tasks.assigneeId)),
    ]);
  }

  TaskItem _map(TypedResult r) => TaskItem(
        task: r.readTable(db.tasks),
        projectName: r.readTable(db.projects).name,
        assigneeName: r.readTableOrNull(db.users)?.name,
      );

  Expression<bool> _where(TaskQuery q) {
    Expression<bool> e = db.tasks.deletedAt.isNull();
    if (q.search.trim().isNotEmpty) {
      final s = '%${q.search.trim()}%';
      e = e & (db.tasks.title.like(s) | db.tasks.description.like(s));
    }
    if (q.status != null) e = e & db.tasks.status.equals(q.status!.name);
    if (q.priority != null) e = e & db.tasks.priority.equals(q.priority!.name);
    if (q.assigneeId != null) e = e & db.tasks.assigneeId.equals(q.assigneeId!);
    if (q.projectId != null) e = e & db.tasks.projectId.equals(q.projectId!);
    return e;
  }

  List<OrderingTerm> _order(TaskSort sort) => switch (sort) {
        TaskSort.createdDesc => [OrderingTerm.desc(db.tasks.createdAt), OrderingTerm.desc(db.tasks.id)],
        TaskSort.createdAsc => [OrderingTerm.asc(db.tasks.createdAt), OrderingTerm.asc(db.tasks.id)],
        TaskSort.deadlineAsc => [
            OrderingTerm(expression: db.tasks.deadline, nulls: NullsOrder.last),
            OrderingTerm.asc(db.tasks.id)
          ],
        TaskSort.deadlineDesc => [
            OrderingTerm(expression: db.tasks.deadline, mode: OrderingMode.desc, nulls: NullsOrder.last),
            OrderingTerm.asc(db.tasks.id)
          ],
      };

  /// Поиск + фильтры + сортировка + пагинация, реактивно (watch)
  Stream<List<TaskItem>> watchTasks(TaskQuery q, {int limit = 20, int offset = 0}) {
    final s = _joined()
      ..where(_where(q))
      ..orderBy(_order(q.sort))
      ..limit(limit, offset: offset);
    return s.watch().map((rows) => rows.map(_map).toList());
  }

  Future<List<TaskItem>> getTasks(TaskQuery q, {int limit = 20, int offset = 0}) async {
    final s = _joined()
      ..where(_where(q))
      ..orderBy(_order(q.sort))
      ..limit(limit, offset: offset);
    return (await s.get()).map(_map).toList();
  }

  Stream<int> watchCount(TaskQuery q) {
    final count = db.tasks.id.count();
    final s = db.selectOnly(db.tasks)
      ..addColumns([count])
      ..where(_where(q));
    return s.map((r) => r.read(count) ?? 0).watchSingle();
  }

  Stream<TaskItem?> watchTask(int id) {
    final s = _joined()..where(db.tasks.id.equals(id));
    return s.watchSingleOrNull().map((r) => r == null ? null : _map(r));
  }

  Stream<List<TaskItem>> watchDeleted() {
    final s = _joined()
      ..where(db.tasks.deletedAt.isNotNull())
      ..orderBy([OrderingTerm.desc(db.tasks.deletedAt)]);
    return s.watch().map((rows) => rows.map(_map).toList());
  }

  // ---------------- История ----------------

  Stream<List<HistoryItem>> watchHistory(int taskId) {
    final s = db.select(db.taskHistory).join([
      leftOuterJoin(db.users, db.users.id.equalsExp(db.taskHistory.changedBy)),
    ])
      ..where(db.taskHistory.taskId.equals(taskId))
      ..orderBy([OrderingTerm.desc(db.taskHistory.id)]);
    return s.watch().map((rows) => rows
        .map((r) => HistoryItem(row: r.readTable(db.taskHistory), userName: r.readTableOrNull(db.users)?.name))
        .toList());
  }

  Future<List<TaskHistoryRow>> history(int taskId) => (db.select(db.taskHistory)
        ..where((h) => h.taskId.equals(taskId))
        ..orderBy([(h) => OrderingTerm.asc(h.id)]))
      .get();

  // ---------------- Комментарии ----------------

  Future<int> addComment(int taskId, int authorId, String body) async {
    if (body.trim().isEmpty) throw AppException('Пустой комментарий');
    final t = await (db.select(db.tasks)..where((t) => t.id.equals(taskId))).getSingleOrNull();
    if (t == null) throw AppException('Нельзя комментировать несуществующую задачу');
    return db.into(db.comments).insert(CommentsCompanion.insert(
          taskId: taskId,
          authorId: authorId,
          body: body.trim(),
          createdAt: DateTime.now(),
        ));
  }

  /// Удалять комментарий может только его автор
  Future<void> deleteComment(int commentId, int byUserId) async {
    final c = await (db.select(db.comments)..where((c) => c.id.equals(commentId))).getSingleOrNull();
    if (c == null) return;
    if (c.authorId != byUserId) throw AppException('Удалить комментарий может только автор');
    await (db.delete(db.comments)..where((x) => x.id.equals(commentId))).go();
  }

  Stream<List<CommentItem>> watchComments(int taskId) {
    final s = db.select(db.comments).join([
      innerJoin(db.users, db.users.id.equalsExp(db.comments.authorId)),
    ])
      ..where(db.comments.taskId.equals(taskId))
      ..orderBy([OrderingTerm.asc(db.comments.createdAt)]);
    return s.watch().map((rows) =>
        rows.map((r) => CommentItem(row: r.readTable(db.comments), authorName: r.readTable(db.users).name)).toList());
  }

  // ---------------- Вложения (в БД только путь) ----------------

  Future<int> addAttachment(int taskId, String fileName, String filePath) async {
    await _task(taskId);
    return db.into(db.attachments).insert(AttachmentsCompanion.insert(
          taskId: taskId,
          fileName: fileName,
          filePath: filePath,
          addedAt: DateTime.now(),
        ));
  }

  Future<void> deleteAttachment(int id) => (db.delete(db.attachments)..where((a) => a.id.equals(id))).go();

  Stream<List<AttachmentRow>> watchAttachments(int taskId) =>
      (db.select(db.attachments)..where((a) => a.taskId.equals(taskId))).watch();
}
