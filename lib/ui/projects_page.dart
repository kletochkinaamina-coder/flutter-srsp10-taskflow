import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../database/app_database.dart';
import '../models/enums.dart';
import '../models/models.dart';
import '../repositories/project_repository.dart';
import '../repositories/user_repository.dart';
import '../state/cubits.dart';
import 'common.dart';
import 'task_form.dart';
import 'tasks_view.dart';

class ProjectsPage extends StatelessWidget {
  const ProjectsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (c) => StreamCubit<List<ProjectRow>>(c.read<ProjectRepository>().watchAll()),
      child: Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'projects',
          onPressed: () => showProjectForm(context),
          icon: const Icon(Icons.add),
          label: const Text('Проект'),
        ),
        body: BlocBuilder<StreamCubit<List<ProjectRow>>, DataState<List<ProjectRow>>>(
          builder: (context, s) => dataBuilder(s, (list) {
            if (list.isEmpty) return const EmptyView('Проектов пока нет.\nСначала создайте пользователей, затем проект.');
            return ListView.builder(
              padding: const EdgeInsets.only(bottom: 80),
              itemCount: list.length,
              itemBuilder: (c, i) {
                final p = list[i];
                final st = ProjectStatus.parse(p.status);
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(p.name),
                    subtitle: Text(p.description.isEmpty ? 'Создан ${fmtDate(p.createdAt)}' : p.description,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: Pill(st.title, st == ProjectStatus.active ? Colors.green : Colors.grey),
                    onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ProjectDetailPage(projectId: p.id))),
                  ),
                );
              },
            );
          }),
        ),
      ),
    );
  }
}

/// Диалог создания / редактирования проекта
Future<void> showProjectForm(BuildContext context, {ProjectRow? project}) async {
  final name = TextEditingController(text: project?.name);
  final desc = TextEditingController(text: project?.description);
  var status = project == null ? ProjectStatus.active : ProjectStatus.parse(project.status);
  DateTime? end = project?.endDate;
  final repo = context.read<ProjectRepository>();
  await showDialog<void>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, setState) => AlertDialog(
        title: Text(project == null ? 'Новый проект' : 'Редактирование'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Название *')),
            TextField(controller: desc, maxLines: 2, decoration: const InputDecoration(labelText: 'Описание')),
            DropdownButtonFormField<ProjectStatus>(
              initialValue: status,
              decoration: const InputDecoration(labelText: 'Статус'),
              items: [for (final s in ProjectStatus.values) DropdownMenuItem(value: s, child: Text(s.title))],
              onChanged: (v) => setState(() => status = v!),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Завершение: ${fmtDate(end)}'),
              trailing: const Icon(Icons.event),
              onTap: () async {
                final d = await pickDate(dc, end);
                if (d != null) setState(() => end = d);
              },
            ),
            if (project == null)
              const Text('Текущий пользователь станет владельцем (Owner)', style: TextStyle(fontSize: 12)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Отмена')),
          FilledButton(
            onPressed: () async {
              final ok = await runAction(context, () async {
                if (project == null) {
                  await repo.create(name.text, desc.text, endDate: end, status: status, ownerId: currentUserId(context));
                } else {
                  await repo.update(project.id, name.text, desc.text, end, status);
                }
              });
              if (ok && dc.mounted) Navigator.pop(dc);
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    ),
  );
}

class ProjectDetailPage extends StatelessWidget {
  const ProjectDetailPage({super.key, required this.projectId});

  final int projectId;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<ProjectRepository>();
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => StreamCubit<ProjectRow?>(repo.watchById(projectId))),
        BlocProvider(create: (_) => StreamCubit<List<MemberItem>>(repo.watchMembers(projectId))),
      ],
      child: DefaultTabController(
        length: 2,
        child: BlocBuilder<StreamCubit<ProjectRow?>, DataState<ProjectRow?>>(
          builder: (context, s) {
            final p = s.data;
            return Scaffold(
              appBar: AppBar(
                title: Text(p?.name ?? 'Проект'),
                actions: p == null
                    ? null
                    : [
                        IconButton(icon: const Icon(Icons.edit), onPressed: () => showProjectForm(context, project: p)),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (!await confirm(context, 'Удалить проект вместе со всеми задачами?')) return;
                            if (!context.mounted) return;
                            final ok = await runAction(context, () => repo.delete(projectId));
                            if (ok && context.mounted) Navigator.pop(context);
                          },
                        ),
                      ],
                bottom: const TabBar(tabs: [Tab(text: 'Задачи'), Tab(text: 'Участники')]),
              ),
              floatingActionButton: FloatingActionButton(
                heroTag: 'ptask',
                tooltip: 'Новая задача',
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => TaskFormPage(projectId: projectId))),
                child: const Icon(Icons.add_task),
              ),
              body: p == null
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(children: [
                      TasksView(initial: TaskQuery(projectId: projectId), showProject: false),
                      _MembersTab(projectId),
                    ]),
            );
          },
        ),
      ),
    );
  }
}

class _MembersTab extends StatelessWidget {
  const _MembersTab(this.projectId);

  final int projectId;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<ProjectRepository>();
    return BlocBuilder<StreamCubit<List<MemberItem>>, DataState<List<MemberItem>>>(
      builder: (context, s) => dataBuilder(s, (members) {
        return ListView(padding: const EdgeInsets.only(bottom: 80), children: [
          ListTile(
            leading: const Icon(Icons.person_add),
            title: const Text('Добавить участника'),
            onTap: () async {
              final all = await context.read<UserRepository>().getAll();
              final ids = members.map((m) => m.user.id).toSet();
              if (!context.mounted) return;
              final u = await pickUser(context, all.where((u) => !ids.contains(u.id)).toList());
              if (u == null || !context.mounted) return;
              await runAction(context, () => repo.addMember(projectId, u.id, MemberRole.member),
                  success: '${u.name} добавлен(а)');
            },
          ),
          const Divider(),
          if (members.isEmpty) const EmptyView('Участников нет'),
          for (final m in members)
            ListTile(
              leading: CircleAvatar(child: Text(m.user.name.characters.first)),
              title: Text(m.user.name),
              subtitle: Text(m.user.email),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                DropdownButton<MemberRole>(
                  value: m.role,
                  underline: const SizedBox(),
                  items: [for (final r in MemberRole.values) DropdownMenuItem(value: r, child: Text(r.title))],
                  onChanged: (r) => runAction(context, () => repo.changeRole(projectId, m.user.id, r!)),
                ),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () async {
                    if (!await confirm(context, 'Удалить ${m.user.name} из проекта? Его задачи останутся без исполнителя.')) return;
                    if (context.mounted) await runAction(context, () => repo.removeMember(projectId, m.user.id));
                  },
                ),
              ]),
            ),
        ]);
      }),
    );
  }
}
