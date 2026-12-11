import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../database/app_database.dart';
import '../models/enums.dart';
import '../models/models.dart';
import '../repositories/task_repository.dart';
import '../repositories/user_repository.dart';
import '../state/cubits.dart';
import 'common.dart';
import 'task_detail_page.dart';

/// Список задач с поиском, фильтрами, сортировкой и пагинацией
class TasksView extends StatelessWidget {
  const TasksView({super.key, this.initial = const TaskQuery(), this.showProject = true});

  final TaskQuery initial;
  final bool showProject;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (c) => TaskListCubit(c.read<TaskRepository>(), initial: initial),
      child: _TasksBody(showProject: showProject, fixedAssignee: initial.assigneeId != null),
    );
  }
}

class _TasksBody extends StatefulWidget {
  const _TasksBody({required this.showProject, required this.fixedAssignee});

  final bool showProject;
  final bool fixedAssignee;

  @override
  State<_TasksBody> createState() => _TasksBodyState();
}

class _TasksBodyState extends State<_TasksBody> {
  final _search = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Пагинация: подгружаем следующую страницу у конца списка
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) {
        context.read<TaskListCubit>().loadMore();
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _pickAssignee(TaskListCubit cubit) async {
    final users = await context.read<UserRepository>().getAll();
    if (!mounted) return;
    final u = await pickUser(context, users, title: 'Фильтр по исполнителю');
    cubit.setQuery(cubit.state.query.copyWith(assigneeId: () => u?.id));
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TaskListCubit>();
    return BlocBuilder<TaskListCubit, TaskListState>(
      builder: (context, s) {
        final q = s.query;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: 'Поиск по названию и описанию',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: q.search.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _search.clear();
                            cubit.setQuery(q.copyWith(search: ''));
                          }),
                ),
                onChanged: (v) => cubit.setQuery(q.copyWith(search: v)),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(children: [
                _menu<TaskStatus?>(
                  label: q.status?.title ?? 'Статус',
                  active: q.status != null,
                  items: [null, ...TaskStatus.values],
                  text: (v) => v?.title ?? 'Все статусы',
                  onSelected: (v) => cubit.setQuery(q.copyWith(status: () => v)),
                ),
                _menu<TaskPriority?>(
                  label: q.priority?.title ?? 'Приоритет',
                  active: q.priority != null,
                  items: [null, ...TaskPriority.values],
                  text: (v) => v?.title ?? 'Все приоритеты',
                  onSelected: (v) => cubit.setQuery(q.copyWith(priority: () => v)),
                ),
                if (!widget.fixedAssignee)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: FilterChip(
                      label: Text(q.assigneeId == null ? 'Исполнитель' : 'Исполнитель ✓'),
                      selected: q.assigneeId != null,
                      onSelected: (_) => _pickAssignee(cubit),
                    ),
                  ),
                _menu<TaskSort>(
                  label: q.sort.title,
                  active: false,
                  icon: Icons.sort,
                  items: TaskSort.values,
                  text: (v) => v.title,
                  onSelected: (v) => cubit.setQuery(q.copyWith(sort: v)),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Найдено: ${s.total} · показано ${s.items.length}',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            ),
            Expanded(
              child: s.loading
                  ? const Center(child: CircularProgressIndicator())
                  : s.items.isEmpty
                      ? const EmptyView('Задач нет')
                      : ListView.builder(
                          controller: _scroll,
                          itemCount: s.items.length + (s.hasMore ? 1 : 0),
                          itemBuilder: (c, i) {
                            if (i == s.items.length) {
                              return Center(
                                child: TextButton(onPressed: cubit.loadMore, child: const Text('Загрузить ещё')),
                              );
                            }
                            return TaskTile(s.items[i], showProject: widget.showProject);
                          },
                        ),
            ),
          ],
        );
      },
    );
  }

  Widget _menu<T>({
    required String label,
    required bool active,
    required List<T> items,
    required String Function(T) text,
    required void Function(T) onSelected,
    IconData icon = Icons.filter_list,
  }) {
    return Padding(
      padding: const EdgeInsets.all(4),
      child: PopupMenuButton<int>(
        onSelected: (i) => onSelected(items[i]),
        itemBuilder: (_) => [for (var i = 0; i < items.length; i++) PopupMenuItem(value: i, child: Text(text(items[i])))],
        child: Chip(
          avatar: Icon(icon, size: 16),
          label: Text(label),
          backgroundColor: active ? Theme.of(context).colorScheme.primaryContainer : null,
        ),
      ),
    );
  }
}

class TaskTile extends StatelessWidget {
  const TaskTile(this.item, {super.key, this.showProject = true, this.trailing});

  final TaskItem item;
  final bool showProject;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = item.task;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TaskDetailPage(taskId: t.id))),
        title: Text(t.title, style: TextStyle(decoration: item.status == TaskStatus.done ? TextDecoration.lineThrough : null)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Pill(item.status.title, statusColor(item.status)),
            Pill(item.priority.title, priorityColor(item.priority)),
            if (showProject) Text(item.projectName, style: const TextStyle(fontSize: 12)),
            Text('👤 ${item.assigneeName ?? 'не назначен'}', style: const TextStyle(fontSize: 12)),
            if (t.deadline != null)
              Text('⏰ ${fmtDate(t.deadline)}',
                  style: TextStyle(fontSize: 12, color: item.isOverdue ? Colors.red : null)),
          ]),
        ),
        trailing: trailing,
      ),
    );
  }
}

/// Пользователи проекта — для выбора исполнителя
Future<UserRow?> pickMember(BuildContext context, List<UserRow> members) =>
    pickUser(context, members, title: 'Исполнитель (участники проекта)');
