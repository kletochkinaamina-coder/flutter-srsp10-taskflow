import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../database/app_database.dart';
import '../models/models.dart';
import '../repositories/user_repository.dart';
import '../state/cubits.dart';
import 'common.dart';
import 'tasks_view.dart';

class UsersPage extends StatelessWidget {
  const UsersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.read<UserRepository>();
    return BlocProvider(
      create: (_) => StreamCubit<List<UserRow>>(repo.watchAll()),
      child: Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'users',
          onPressed: () => showUserForm(context),
          icon: const Icon(Icons.person_add),
          label: const Text('Пользователь'),
        ),
        body: BlocBuilder<StreamCubit<List<UserRow>>, DataState<List<UserRow>>>(
          builder: (context, s) => dataBuilder(s, (list) {
            if (list.isEmpty) return const EmptyView('Пользователей нет');
            return ListView.builder(
              padding: const EdgeInsets.only(bottom: 80),
              itemCount: list.length,
              itemBuilder: (c, i) {
                final u = list[i];
                return ListTile(
                  leading: CircleAvatar(child: Text(u.name.characters.first)),
                  title: Text(u.name),
                  subtitle: Text('${u.email} · с ${fmtDate(u.registeredAt)}'),
                  onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => UserTasksPage(user: u))),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'edit') return showUserForm(context, user: u);
                      if (!await confirm(context, 'Удалить ${u.name}?')) return;
                      if (context.mounted) await runAction(context, () => repo.delete(u.id), success: 'Удалён');
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Изменить')),
                      PopupMenuItem(value: 'delete', child: Text('Удалить')),
                    ],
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

Future<void> showUserForm(BuildContext context, {UserRow? user}) async {
  final name = TextEditingController(text: user?.name);
  final email = TextEditingController(text: user?.email);
  final repo = context.read<UserRepository>();
  await showDialog<void>(
    context: context,
    builder: (dc) => AlertDialog(
      title: Text(user == null ? 'Новый пользователь' : 'Редактирование'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Имя *')),
        TextField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email * (уникальный)')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Отмена')),
        FilledButton(
          onPressed: () async {
            final ok = await runAction(context, () async {
              if (user == null) {
                await repo.create(name.text, email.text);
              } else {
                await repo.update(user.id, name.text, email.text);
              }
            });
            if (ok && dc.mounted) Navigator.pop(dc);
          },
          child: const Text('Сохранить'),
        ),
      ],
    ),
  );
}

/// Все задачи конкретного исполнителя
class UserTasksPage extends StatelessWidget {
  const UserTasksPage({super.key, required this.user});

  final UserRow user;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Задачи: ${user.name}')),
        body: TasksView(initial: TaskQuery(assigneeId: user.id)),
      );
}
