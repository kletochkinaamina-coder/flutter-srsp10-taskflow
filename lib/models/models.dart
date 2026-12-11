import '../database/app_database.dart';
import 'enums.dart';

/// Ошибка бизнес-правила (проверка данных перед сохранением)
class AppException implements Exception {
  AppException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Задача + имя проекта и исполнителя (результат JOIN-запроса)
class TaskItem {
  TaskItem({required this.task, required this.projectName, this.assigneeName});

  final TaskRow task;
  final String projectName;
  final String? assigneeName;

  TaskStatus get status => TaskStatus.parse(task.status);
  TaskPriority get priority => TaskPriority.parse(task.priority);

  bool get isOverdue =>
      task.deadline != null && !status.isFinished && task.deadline!.isBefore(DateTime.now());
}

/// Участник проекта
class MemberItem {
  MemberItem({required this.user, required this.role});

  final UserRow user;
  final MemberRole role;
}

/// Запись истории + имя автора изменения
class HistoryItem {
  HistoryItem({required this.row, this.userName});

  final TaskHistoryRow row;
  final String? userName;
}

/// Комментарий + имя автора
class CommentItem {
  CommentItem({required this.row, required this.authorName});

  final CommentRow row;
  final String authorName;
}

/// Параметры списка задач: поиск, фильтры, сортировка, страница
class TaskQuery {
  const TaskQuery({
    this.search = '',
    this.status,
    this.priority,
    this.assigneeId,
    this.projectId,
    this.sort = TaskSort.createdDesc,
  });

  final String search;
  final TaskStatus? status;
  final TaskPriority? priority;
  final int? assigneeId;
  final int? projectId;
  final TaskSort sort;

  TaskQuery copyWith({
    String? search,
    TaskStatus? Function()? status,
    TaskPriority? Function()? priority,
    int? Function()? assigneeId,
    int? Function()? projectId,
    TaskSort? sort,
  }) {
    return TaskQuery(
      search: search ?? this.search,
      status: status != null ? status() : this.status,
      priority: priority != null ? priority() : this.priority,
      assigneeId: assigneeId != null ? assigneeId() : this.assigneeId,
      projectId: projectId != null ? projectId() : this.projectId,
      sort: sort ?? this.sort,
    );
  }
}

/// Данные для экрана статистики
class DashboardStats {
  DashboardStats({
    required this.projects,
    required this.tasks,
    required this.done,
    required this.notDone,
    required this.overdue,
    required this.byPriority,
    required this.byAssignee,
    required this.projectProgress,
  });

  final int projects;
  final int tasks;
  final int done;
  final int notDone;
  final int overdue;
  final Map<String, int> byPriority;
  final List<(String, int)> byAssignee;
  final List<(String, double)> projectProgress; // процент 0..100
}
