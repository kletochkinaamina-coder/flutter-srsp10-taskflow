import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../models/models.dart';

/// Пользователи: создание, изменение, удаление, список
class UserRepository {
  UserRepository(this.db);

  final AppDatabase db;

  final _emailRegExp = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  void _validate(String name, String email) {
    if (name.trim().isEmpty) throw AppException('Введите имя');
    if (!_emailRegExp.hasMatch(email.trim())) throw AppException('Некорректный email');
  }

  Future<bool> _emailTaken(String email, {int? exceptId}) async {
    final q = db.select(db.users)..where((u) => u.email.equals(email.trim().toLowerCase()));
    if (exceptId != null) q.where((u) => u.id.equals(exceptId).not());
    return (await q.get()).isNotEmpty;
  }

  Future<int> create(String name, String email, {DateTime? registeredAt}) async {
    _validate(name, email);
    if (await _emailTaken(email)) throw AppException('Пользователь с таким email уже есть');
    return db.into(db.users).insert(UsersCompanion.insert(
          name: name.trim(),
          email: email.trim().toLowerCase(),
          registeredAt: registeredAt ?? DateTime.now(),
        ));
  }

  Future<void> update(int id, String name, String email) async {
    _validate(name, email);
    if (await _emailTaken(email, exceptId: id)) throw AppException('Пользователь с таким email уже есть');
    await (db.update(db.users)..where((u) => u.id.equals(id))).write(
      UsersCompanion(name: Value(name.trim()), email: Value(email.trim().toLowerCase())),
    );
  }

  /// Удалять нельзя, если у пользователя есть незавершённые задачи
  Future<void> delete(int id) async {
    final open = await db
        .customSelect(
          "SELECT COUNT(*) AS c FROM tasks WHERE assignee_id = ? AND deleted_at IS NULL "
          "AND status IN ('todo', 'inProgress')",
          variables: [Variable.withInt(id)],
          readsFrom: {db.tasks},
        )
        .getSingle();
    if (open.read<int>('c') > 0) {
      throw AppException('Нельзя удалить: у пользователя есть незавершённые задачи');
    }
    await (db.delete(db.users)..where((u) => u.id.equals(id))).go();
  }

  Stream<List<UserRow>> watchAll() =>
      (db.select(db.users)..orderBy([(u) => OrderingTerm(expression: u.name)])).watch();

  Future<List<UserRow>> getAll() =>
      (db.select(db.users)..orderBy([(u) => OrderingTerm(expression: u.name)])).get();

  Future<UserRow?> byId(int id) => (db.select(db.users)..where((u) => u.id.equals(id))).getSingleOrNull();
}
