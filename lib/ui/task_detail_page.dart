import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../database/app_database.dart';
import '../models/enums.dart';
import '../models/models.dart';
import '../repositories/project_repository.dart';
import '../repositories/task_repository.dart';
import '../state/cubits.dart';
import 'common.dart';
import 'task_form.dart';

/// Карточка задачи: статус, Undo, исполнитель, история, комментарии, вложения
class TaskDetailPage extends StatelessWidget {
  const TaskDetailPage({super.key, required this.taskId});

  final int taskId;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<TaskRepository>();
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => StreamCubit<TaskItem?>(repo.watchTask(taskId))),
        BlocProvider(create: (_) => StreamCubit<List<HistoryItem>>(repo.watchHistory(taskId))),
        BlocProvider(create: (_) => StreamCubit<List<CommentItem>>(repo.watchComments(taskId))),
        BlocProvider(create: (_) => StreamCubit<List<AttachmentRow>>(repo.watchAttachments(taskId))),
      ],
      child: DefaultTabController(
        length: 3,
        child: BlocBuilder<StreamCubit<TaskItem?>, DataState<TaskItem?>>(
          builder: (context, s) {
            final item = s.data;
            return Scaffold(
              appBar: AppBar(
                title: Text(item?.task.title ?? 'Задача'),
                actions: item == null
                    ? null
                    : [
                        IconButton(
                          tooltip: 'Редактировать',
                          icon: const Icon(Icons.edit),
                          onPressed: () => Navigator.push(
                              context, MaterialPageRoute(builder: (_) => TaskFormPage(task: item.task))),
                        ),
                        IconButton(
                          tooltip: 'В корзину',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (!await confirm(context, 'Переместить задачу в корзину?')) return;
                            if (!context.mounted) return;
                            final ok = await runAction(context, () => repo.softDelete(taskId), success: 'Задача в корзине');
                            if (ok && context.mounted) Navigator.pop(context);
                          },
                        ),
                      ],
                bottom: const TabBar(tabs: [
                  Tab(text: 'Детали'),
                  Tab(text: 'История'),
                  Tab(text: 'Файлы и чат'),
                ]),
              ),
              body: item == null
                  ? (s.loading ? const Center(child: CircularProgressIndicator()) : const EmptyView('Задача удалена'))
                  : TabBarView(children: [
                      _DetailsTab(item),
                      const _HistoryTab(),
                      _CommentsTab(taskId),
                    ]),
            );
          },
        ),
      ),
    );
  }
}

class _DetailsTab extends StatelessWidget {
  const _DetailsTab(this.item);

  final TaskItem item;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<TaskRepository>();
    final t = item.task;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (t.description.isNotEmpty) Text(t.description, style: Theme.of(context).textTheme.bodyLarge),
        const SizedBox(height: 12),
        _row('Проект', item.projectName),
        _row('Создана', fmtDateTime(t.createdAt)),
        _row('Изменена', fmtDateTime(t.updatedAt)),
        _row('Дедлайн', fmtDate(t.deadline) + (item.isOverdue ? '  (просрочена)' : '')),
        const Divider(height: 32),
        Text('Статус', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final st in TaskStatus.values)
            ChoiceChip(
              label: Text(st.title),
              selected: item.status == st,
              selectedColor: statusColor(st).withValues(alpha: 0.25),
              onSelected: (_) => runAction(context, () => repo.changeStatus(t.id, st, byUserId: currentUserId(context))),
            ),
        ]),
        FutureBuilder<bool>(
          // пересчитывается при каждом обновлении задачи
          key: ValueKey(t.updatedAt),
          future: repo.canUndo(t.id),
          builder: (c, snap) => Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: snap.data == true
                  ? () => runAction(context, () => repo.undoLastStatus(t.id, byUserId: currentUserId(context)),
                      success: 'Статус возвращён')
                  : null,
              icon: const Icon(Icons.undo),
              label: const Text('Отменить последнее изменение статуса'),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text('Приоритет', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final p in TaskPriority.values)
            ChoiceChip(
              label: Text(p.title),
              selected: item.priority == p,
              selectedColor: priorityColor(p).withValues(alpha: 0.25),
              onSelected: (_) => runAction(context, () => repo.changePriority(t.id, p)),
            ),
        ]),
        const Divider(height: 32),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.person),
          title: Text('Исполнитель: ${item.assigneeName ?? 'не назначен'}'),
          trailing: const Icon(Icons.swap_horiz),
          onTap: () async {
            final members = await context.read<ProjectRepository>().members(t.projectId);
            if (!context.mounted) return;
            final u = await pickUser(context, members, title: 'Назначить (участники проекта)');
            if (u == null || !context.mounted) return;
            await runAction(context, () => repo.reassign(t.id, u.id, byUserId: currentUserId(context)),
                success: 'Исполнитель изменён');
          },
        ),
      ],
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [SizedBox(width: 90, child: Text(k, style: const TextStyle(color: Colors.grey))), Expanded(child: Text(v))]),
      );
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab();

  String _st(String? s) => s == null ? '—' : TaskStatus.parse(s).title;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<StreamCubit<List<HistoryItem>>, DataState<List<HistoryItem>>>(
      builder: (context, s) => dataBuilder(s, (list) {
        if (list.isEmpty) return const EmptyView('История пуста');
        return ListView.separated(
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (c, i) {
            final h = list[i].row;
            final text = switch (h.event) {
              'created' => 'Создана со статусом «${_st(h.newStatus)}»',
              'assignee' => h.note,
              'undo' => 'Отмена: «${_st(h.oldStatus)}» → «${_st(h.newStatus)}»',
              _ => '«${_st(h.oldStatus)}» → «${_st(h.newStatus)}»',
            };
            return ListTile(
              leading: Icon(switch (h.event) {
                'created' => Icons.add_circle_outline,
                'assignee' => Icons.person_outline,
                'undo' => Icons.undo,
                _ => Icons.swap_horiz,
              }),
              title: Text(text),
              subtitle: Text('${list[i].userName ?? 'система'} · ${fmtDateTime(h.changedAt)}'),
            );
          },
        );
      }),
    );
  }
}

class _CommentsTab extends StatefulWidget {
  const _CommentsTab(this.taskId);

  final int taskId;

  @override
  State<_CommentsTab> createState() => _CommentsTabState();
}

class _CommentsTabState extends State<_CommentsTab> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _attach() async {
    final res = await FilePicker.pickFiles();
    final f = res.isEmpty ? null : res.first;
    if (f == null || f.path == null || !mounted) return;
    // В БД сохраняется только путь к файлу, не содержимое
    await runAction(context, () => context.read<TaskRepository>().addAttachment(widget.taskId, f.name, f.path!),
        success: 'Файл прикреплён');
  }

  Future<void> _send() async {
    final me = currentUserId(context);
    if (me == null) {
      showMessage(context, 'Выберите текущего пользователя (иконка вверху на главном экране)', error: true);
      return;
    }
    final ok = await runAction(context, () => context.read<TaskRepository>().addComment(widget.taskId, me, _text.text));
    if (ok) _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<TaskRepository>();
    return Column(children: [
      Expanded(
        child: ListView(children: [
          ListTile(
            title: const Text('Вложения', style: TextStyle(fontWeight: FontWeight.bold)),
            trailing: IconButton(icon: const Icon(Icons.attach_file), onPressed: _attach),
          ),
          BlocBuilder<StreamCubit<List<AttachmentRow>>, DataState<List<AttachmentRow>>>(
            builder: (c, s) => dataBuilder(s, (files) => Column(children: [
                  if (files.isEmpty) const ListTile(dense: true, title: Text('Нет файлов')),
                  for (final a in files)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.insert_drive_file_outlined),
                      title: Text(a.fileName),
                      subtitle: Text(a.filePath, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                          icon: const Icon(Icons.close), onPressed: () => runAction(context, () => repo.deleteAttachment(a.id))),
                    ),
                ])),
          ),
          const Divider(),
          const ListTile(title: Text('Комментарии', style: TextStyle(fontWeight: FontWeight.bold))),
          BlocBuilder<StreamCubit<List<CommentItem>>, DataState<List<CommentItem>>>(
            builder: (c, s) => dataBuilder(s, (list) => Column(children: [
                  if (list.isEmpty) const ListTile(dense: true, title: Text('Комментариев нет')),
                  for (final cm in list)
                    ListTile(
                      leading: CircleAvatar(child: Text(cm.authorName.characters.first)),
                      title: Text(cm.row.body),
                      subtitle: Text('${cm.authorName} · ${fmtDateTime(cm.row.createdAt)}'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => runAction(context, () async {
                          final me = currentUserId(context);
                          if (me == null) throw AppException('Выберите текущего пользователя');
                          await repo.deleteComment(cm.row.id, me);
                        }),
                      ),
                    ),
                ])),
          ),
        ]),
      ),
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _text,
                decoration: const InputDecoration(hintText: 'Комментарий...', border: OutlineInputBorder(), isDense: true),
              ),
            ),
            IconButton(icon: const Icon(Icons.send), onPressed: _send),
          ]),
        ),
      ),
    ]);
  }
}
