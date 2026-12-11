import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../database/app_database.dart';
import '../models/enums.dart';
import '../repositories/project_repository.dart';
import '../repositories/task_repository.dart';
import 'common.dart';

/// Создание / редактирование задачи
class TaskFormPage extends StatefulWidget {
  const TaskFormPage({super.key, this.projectId, this.task});

  final int? projectId;
  final TaskRow? task;

  @override
  State<TaskFormPage> createState() => _TaskFormPageState();
}

class _TaskFormPageState extends State<TaskFormPage> {
  late final _title = TextEditingController(text: widget.task?.title);
  late final _desc = TextEditingController(text: widget.task?.description);
  late int? _projectId = widget.task?.projectId ?? widget.projectId;
  late int? _assigneeId = widget.task?.assigneeId;
  late TaskPriority _priority = widget.task == null ? TaskPriority.medium : TaskPriority.parse(widget.task!.priority);
  late DateTime? _deadline = widget.task?.deadline;
  List<ProjectRow> _projects = [];
  List<UserRow> _members = [];

  bool get _editing => widget.task != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = context.read<ProjectRepository>();
    final projects = await repo.getAll();
    final members = _projectId == null ? <UserRow>[] : await repo.members(_projectId!);
    if (!mounted) return;
    setState(() {
      _projects = projects;
      _members = members;
    });
  }

  Future<void> _save() async {
    final repo = context.read<TaskRepository>();
    final ok = await runAction(context, () async {
      if (_editing) {
        await repo.update(widget.task!.id,
            title: _title.text, description: _desc.text, priority: _priority, deadline: _deadline);
      } else {
        if (_projectId == null) throw Exception('Выберите проект');
        await repo.create(
          projectId: _projectId!,
          title: _title.text,
          description: _desc.text,
          assigneeId: _assigneeId,
          priority: _priority,
          deadline: _deadline,
          byUserId: currentUserId(context),
        );
      }
    });
    if (ok && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Редактирование задачи' : 'Новая задача')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Название *')),
          const SizedBox(height: 8),
          TextField(controller: _desc, maxLines: 3, decoration: const InputDecoration(labelText: 'Описание')),
          const SizedBox(height: 16),
          if (!_editing) ...[
            DropdownButtonFormField<int>(
              initialValue: _projectId,
              decoration: const InputDecoration(labelText: 'Проект *'),
              items: [for (final p in _projects) DropdownMenuItem(value: p.id, child: Text(p.name))],
              onChanged: (v) {
                setState(() {
                  _projectId = v;
                  _assigneeId = null;
                });
                _load();
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int?>(
              key: ValueKey(_projectId),
              initialValue: _assigneeId,
              decoration: const InputDecoration(labelText: 'Исполнитель (только участники проекта)'),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('Не назначен')),
                for (final u in _members) DropdownMenuItem<int?>(value: u.id, child: Text(u.name)),
              ],
              onChanged: (v) => setState(() => _assigneeId = v),
            ),
            const SizedBox(height: 8),
          ],
          DropdownButtonFormField<TaskPriority>(
            initialValue: _priority,
            decoration: const InputDecoration(labelText: 'Приоритет'),
            items: [for (final p in TaskPriority.values) DropdownMenuItem(value: p, child: Text(p.title))],
            onChanged: (v) => setState(() => _priority = v!),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text('Дедлайн: ${fmtDate(_deadline)}'),
            trailing: _deadline == null
                ? null
                : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(() => _deadline = null)),
            onTap: () async {
              final d = await pickDate(context, _deadline);
              if (d != null) setState(() => _deadline = DateTime(d.year, d.month, d.day, 18));
            },
          ),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Сохранить')),
        ],
      ),
    );
  }
}
