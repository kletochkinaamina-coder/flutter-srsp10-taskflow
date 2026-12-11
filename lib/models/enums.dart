/// Статусы задачи
enum TaskStatus {
  todo('Ожидает'),
  inProgress('В работе'),
  done('Завершена'),
  cancelled('Отменена');

  const TaskStatus(this.title);
  final String title;

  static TaskStatus parse(String value) => TaskStatus.values.byName(value);

  /// Завершённой считается задача в статусе done или cancelled
  bool get isFinished => this == done || this == cancelled;
}

/// Приоритеты задачи
enum TaskPriority {
  low('Низкий'),
  medium('Средний'),
  high('Высокий'),
  critical('Критический');

  const TaskPriority(this.title);
  final String title;

  static TaskPriority parse(String value) => TaskPriority.values.byName(value);
}

/// Статусы проекта
enum ProjectStatus {
  active('Активный'),
  completed('Завершённый'),
  archived('Архивный');

  const ProjectStatus(this.title);
  final String title;

  static ProjectStatus parse(String value) => ProjectStatus.values.byName(value);
}

/// Роли участника проекта
enum MemberRole {
  owner('Owner'),
  admin('Admin'),
  member('Member');

  const MemberRole(this.title);
  final String title;

  static MemberRole parse(String value) => MemberRole.values.byName(value);
}

/// Сортировка списка задач
enum TaskSort {
  createdDesc('Сначала новые'),
  createdAsc('Сначала старые'),
  deadlineAsc('Ближайший дедлайн'),
  deadlineDesc('Дальний дедлайн');

  const TaskSort(this.title);
  final String title;
}
