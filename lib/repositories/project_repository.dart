import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../models/enums.dart';
import '../models/models.dart';

/// Проекты и их участники
class ProjectRepository {
  ProjectRepository(this.db);

  final AppDatabase db;

  void _validate(String name, DateTime? endDate, DateTime createdAt) {
    if (name.trim().isEmpty) throw AppException('Введите название проекта');
    if (endDate != null && endDate.isBefore(DateTime(createdAt.year, createdAt.month, createdAt.day))) {
      throw AppException('Дата завершения раньше даты создания');
    }
  }

  Future<int> create(String name, String description,
      {DateTime? endDate, ProjectStatus status = ProjectStatus.active, int? ownerId}) async {
    final now = DateTime.now();
    _validate(name, endDate, now);
    return db.transaction(() async {
      final id = await db.into(db.projects).insert(ProjectsCompanion.insert(
            name: name.trim(),
            description: Value(description.trim()),
            createdAt: now,
            endDate: Value(endDate),
            status: Value(status.name),
          ));
      // Создатель проекта сразу становится владельцем
      if (ownerId != null) await addMember(id, ownerId, MemberRole.owner);
      return id;
    });
  }

  Future<void> update(int id, String name, String description, DateTime? endDate, ProjectStatus status) async {
    final project = await byId(id);
    if (project == null) throw AppException('Проект не найден');
    _validate(name, endDate, project.createdAt);
    await (db.update(db.projects)..where((p) => p.id.equals(id))).write(ProjectsCompanion(
      name: Value(name.trim()),
      description: Value(description.trim()),
      endDate: Value(endDate),
      status: Value(status.name),
    ));
  }

  /// Каскадно удаляются участники, задачи, их комментарии, вложения и история
  Future<void> delete(int id) => (db.delete(db.projects)..where((p) => p.id.equals(id))).go();

  Future<ProjectRow?> byId(int id) => (db.select(db.projects)..where((p) => p.id.equals(id))).getSingleOrNull();

  Stream<ProjectRow?> watchById(int id) =>
      (db.select(db.projects)..where((p) => p.id.equals(id))).watchSingleOrNull();

  Stream<List<ProjectRow>> watchAll() =>
      (db.select(db.projects)..orderBy([(p) => OrderingTerm.desc(p.createdAt)])).watch();

  Future<List<ProjectRow>> getAll() => db.select(db.projects).get();

  // ---------- Участники (Many-to-Many) ----------

  Future<bool> isMember(int projectId, int userId) async {
    final row = await (db.select(db.projectMembers)
          ..where((m) => m.projectId.equals(projectId) & m.userId.equals(userId)))
        .getSingleOrNull();
    return row != null;
  }

  Future<void> addMember(int projectId, int userId, MemberRole role) async {
    if (await byId(projectId) == null) throw AppException('Проект не найден');
    if (await isMember(projectId, userId)) throw AppException('Пользователь уже состоит в проекте');
    await db.into(db.projectMembers).insert(
          ProjectMembersCompanion.insert(projectId: projectId, userId: userId, role: Value(role.name)),
        );
  }

  Future<void> changeRole(int projectId, int userId, MemberRole role) async {
    await (db.update(db.projectMembers)..where((m) => m.projectId.equals(projectId) & m.userId.equals(userId)))
        .write(ProjectMembersCompanion(role: Value(role.name)));
  }

  /// Удаление участника: его задачи в этом проекте остаются без исполнителя
  Future<void> removeMember(int projectId, int userId) {
    return db.transaction(() async {
      await (db.update(db.tasks)..where((t) => t.projectId.equals(projectId) & t.assigneeId.equals(userId)))
          .write(const TasksCompanion(assigneeId: Value(null)));
      await (db.delete(db.projectMembers)
            ..where((m) => m.projectId.equals(projectId) & m.userId.equals(userId)))
          .go();
    });
  }

  Stream<List<MemberItem>> watchMembers(int projectId) {
    final q = db.select(db.projectMembers).join([
      innerJoin(db.users, db.users.id.equalsExp(db.projectMembers.userId)),
    ])
      ..where(db.projectMembers.projectId.equals(projectId))
      ..orderBy([OrderingTerm(expression: db.users.name)]);
    return q.watch().map((rows) => rows
        .map((r) => MemberItem(
              user: r.readTable(db.users),
              role: MemberRole.parse(r.readTable(db.projectMembers).role),
            ))
        .toList());
  }

  Future<List<UserRow>> members(int projectId) async {
    final q = db.select(db.users).join([
      innerJoin(db.projectMembers, db.projectMembers.userId.equalsExp(db.users.id)),
    ])
      ..where(db.projectMembers.projectId.equals(projectId));
    return (await q.get()).map((r) => r.readTable(db.users)).toList();
  }
}
