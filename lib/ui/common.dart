import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../database/app_database.dart';
import '../models/enums.dart';
import '../state/cubits.dart';

String two(int v) => v.toString().padLeft(2, '0');

String fmtDate(DateTime? d) => d == null ? '—' : '${two(d.day)}.${two(d.month)}.${d.year}';

String fmtDateTime(DateTime d) => '${fmtDate(d)} ${two(d.hour)}:${two(d.minute)}';

Color priorityColor(TaskPriority p) => switch (p) {
      TaskPriority.low => Colors.green,
      TaskPriority.medium => Colors.blue,
      TaskPriority.high => Colors.orange,
      TaskPriority.critical => Colors.red,
    };

Color statusColor(TaskStatus s) => switch (s) {
      TaskStatus.todo => Colors.grey,
      TaskStatus.inProgress => Colors.indigo,
      TaskStatus.done => Colors.green,
      TaskStatus.cancelled => Colors.brown,
    };

void showMessage(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), backgroundColor: error ? Colors.red.shade700 : null));
}

/// Выполнить действие репозитория и показать ошибку бизнес-правила
Future<bool> runAction(BuildContext context, Future<void> Function() action, {String? success}) async {
  try {
    await action();
    if (success != null && context.mounted) showMessage(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showMessage(context, e.toString(), error: true);
    return false;
  }
}

Future<bool> confirm(BuildContext context, String text) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Да')),
      ],
    ),
  );
  return r ?? false;
}

Future<DateTime?> pickDate(BuildContext context, DateTime? initial) => showDatePicker(
      context: context,
      initialDate: initial ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );

/// Текущий пользователь (от чьего имени изменения)
int? currentUserId(BuildContext context) => context.read<CurrentUserCubit>().state?.id;

class Pill extends StatelessWidget {
  const Pill(this.text, this.color, {super.key});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

/// Выбор пользователя из списка
Future<UserRow?> pickUser(BuildContext context, List<UserRow> users, {String title = 'Выберите пользователя'}) {
  return showDialog<UserRow>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(title),
      children: [
        if (users.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Нет пользователей')),
        for (final u in users)
          SimpleDialogOption(onPressed: () => Navigator.pop(c, u), child: Text('${u.name}  (${u.email})')),
      ],
    ),
  );
}

class EmptyView extends StatelessWidget {
  const EmptyView(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(text, textAlign: TextAlign.center)));
}

/// Обёртка для DataState: загрузка / ошибка / данные
Widget dataBuilder<T>(DataState<T> s, Widget Function(T data) builder) {
  if (s.error != null) return EmptyView('Ошибка: ${s.error}');
  if (s.loading || s.data == null) return const Center(child: CircularProgressIndicator());
  return builder(s.data as T);
}
