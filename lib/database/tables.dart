import 'package:drift/drift.dart';

/// 1. users — пользователи
@DataClassName('UserRow')
class Users extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 100)();
  TextColumn get email => text().unique()(); // UNIQUE: email не повторяется
  DateTimeColumn get registeredAt => dateTime()();
}

/// 2. projects — проекты
@DataClassName('ProjectRow')
class Projects extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 100)();
  TextColumn get description => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get endDate => dateTime().nullable()();
  TextColumn get status => text()
      .withDefault(const Constant('active'))
      .check(status.isIn(const ['active', 'completed', 'archived']))();
}

/// 3. project_members — участники проектов (связь Many-to-Many users <-> projects)
@DataClassName('ProjectMemberRow')
class ProjectMembers extends Table {
  IntColumn get projectId => integer().references(Projects, #id, onDelete: KeyAction.cascade)();
  IntColumn get userId => integer().references(Users, #id, onDelete: KeyAction.cascade)();
  TextColumn get role =>
      text().withDefault(const Constant('member')).check(role.isIn(const ['owner', 'admin', 'member']))();

  // Составной первичный ключ: один пользователь не может быть добавлен в проект дважды
  @override
  Set<Column> get primaryKey => {projectId, userId};
}

/// 4. tasks — задачи (One-to-Many: проект -> задачи, пользователь -> задачи)
@DataClassName('TaskRow')
@TableIndex(name: 'idx_tasks_project', columns: {#projectId})
@TableIndex(name: 'idx_tasks_assignee', columns: {#assigneeId})
@TableIndex(name: 'idx_tasks_status', columns: {#status})
@TableIndex(name: 'idx_tasks_deadline', columns: {#deadline})
@TableIndex(name: 'idx_tasks_created', columns: {#createdAt})
@TableIndex(name: 'idx_tasks_deleted', columns: {#deletedAt})
class Tasks extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text().withLength(min: 1, max: 200)();
  TextColumn get description => text().withDefault(const Constant(''))();
  // Задача не может существовать без проекта: NOT NULL + FOREIGN KEY
  IntColumn get projectId => integer().references(Projects, #id, onDelete: KeyAction.cascade)();
  IntColumn get assigneeId => integer().nullable().references(Users, #id, onDelete: KeyAction.setNull)();
  // Поле появилось во 2-й версии схемы (см. миграцию в app_database.dart)
  TextColumn get priority => text()
      .withDefault(const Constant('medium'))
      .check(priority.isIn(const ['low', 'medium', 'high', 'critical']))();
  TextColumn get status => text()
      .withDefault(const Constant('todo'))
      .check(status.isIn(const ['todo', 'inProgress', 'done', 'cancelled']))();
  DateTimeColumn get deadline => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  // Soft Delete: задача не удаляется, а помечается датой удаления
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

/// 5. comments — комментарии
@DataClassName('CommentRow')
@TableIndex(name: 'idx_comments_task', columns: {#taskId})
class Comments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get taskId => integer().references(Tasks, #id, onDelete: KeyAction.cascade)();
  IntColumn get authorId => integer().references(Users, #id, onDelete: KeyAction.cascade)();
  TextColumn get body => text().withLength(min: 1, max: 2000)();
  DateTimeColumn get createdAt => dateTime()();
}

/// 6. attachments — вложения (храним только путь к файлу)
@DataClassName('AttachmentRow')
@TableIndex(name: 'idx_attachments_task', columns: {#taskId})
class Attachments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get taskId => integer().references(Tasks, #id, onDelete: KeyAction.cascade)();
  TextColumn get fileName => text()();
  TextColumn get filePath => text()();
  DateTimeColumn get addedAt => dateTime()();
}

/// 7. task_history — история изменений задач
@DataClassName('TaskHistoryRow')
@TableIndex(name: 'idx_history_task', columns: {#taskId})
class TaskHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get taskId => integer().references(Tasks, #id, onDelete: KeyAction.cascade)();
  // created / status / assignee / undo
  TextColumn get event => text().withDefault(const Constant('status'))();
  TextColumn get oldStatus => text().nullable()();
  TextColumn get newStatus => text()();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get changedBy => integer().nullable().references(Users, #id, onDelete: KeyAction.setNull)();
  DateTimeColumn get changedAt => dateTime()();
}
