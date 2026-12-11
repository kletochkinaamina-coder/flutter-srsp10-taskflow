import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../models/enums.dart';
import '../models/models.dart';
import '../repositories/stats_repository.dart';
import '../repositories/task_repository.dart';
import '../state/cubits.dart';
import 'common.dart';
import 'tasks_view.dart';

/// Панель статистики (SQL-запросы, автообновление)
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (c) => DashboardCubit(c.read<StatsRepository>()),
      child: BlocBuilder<DashboardCubit, DataState<DashboardStats>>(
        builder: (context, s) => dataBuilder(s, (d) {
          final maxPrio = d.byPriority.values.fold<int>(1, (a, b) => a > b ? a : b);
          return ListView(padding: const EdgeInsets.all(12), children: [
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.3,
              children: [
                _tile('Проекты', d.projects, Colors.indigo),
                _tile('Задачи', d.tasks, Colors.blue),
                _tile('Завершены', d.done, Colors.green),
                _tile('В работе', d.notDone, Colors.orange),
                _tile('Просрочены', d.overdue, Colors.red),
              ],
            ),
            _title(context, 'По приоритетам'),
            for (final p in TaskPriority.values)
              _bar(p.title, d.byPriority[p.name] ?? 0, maxPrio, priorityColor(p)),
            _title(context, 'По исполнителям'),
            if (d.byAssignee.isEmpty) const Text('Нет назначенных задач'),
            for (final (name, c) in d.byAssignee.take(15)) _bar(name, c, d.byAssignee.first.$2, Colors.teal),
            _title(context, 'Выполнение проектов'),
            if (d.projectProgress.isEmpty) const Text('Нет проектов'),
            for (final (name, pct) in d.projectProgress)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$name — ${pct.toStringAsFixed(0)}%'),
                  const SizedBox(height: 2),
                  LinearProgressIndicator(value: pct / 100, minHeight: 6),
                ]),
              ),
          ]);
        }),
      ),
    );
  }

  Widget _title(BuildContext c, String t) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(t, style: Theme.of(c).textTheme.titleMedium),
      );

  Widget _tile(String label, int v, Color color) => Card(
        color: color.withValues(alpha: 0.1),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('$v', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color)),
          Text(label, style: const TextStyle(fontSize: 12)),
        ]),
      );

  Widget _bar(String label, int v, int max, Color color) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          SizedBox(width: 110, child: Text(label, overflow: TextOverflow.ellipsis)),
          Expanded(
            child: LinearProgressIndicator(
                value: max == 0 ? 0 : v / max, minHeight: 10, color: color, backgroundColor: color.withValues(alpha: 0.1)),
          ),
          SizedBox(width: 50, child: Text('  $v')),
        ]),
      );
}

/// Корзина: просмотр, восстановление, полное удаление
class TrashPage extends StatelessWidget {
  const TrashPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.read<TaskRepository>();
    return BlocProvider(
      create: (_) => StreamCubit<List<TaskItem>>(repo.watchDeleted()),
      child: Scaffold(
        appBar: AppBar(title: const Text('Корзина задач')),
        body: BlocBuilder<StreamCubit<List<TaskItem>>, DataState<List<TaskItem>>>(
          builder: (context, s) => dataBuilder(s, (list) {
            if (list.isEmpty) return const EmptyView('Корзина пуста');
            return ListView(children: [
              for (final it in list)
                TaskTile(
                  it,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'Восстановить',
                      icon: const Icon(Icons.restore, color: Colors.green),
                      onPressed: () => runAction(context, () => repo.restore(it.task.id), success: 'Восстановлено'),
                    ),
                    IconButton(
                      tooltip: 'Удалить навсегда',
                      icon: const Icon(Icons.delete_forever, color: Colors.red),
                      onPressed: () async {
                        if (!await confirm(context, 'Удалить задачу навсегда?')) return;
                        if (context.mounted) await runAction(context, () => repo.purge(it.task.id));
                      },
                    ),
                  ]),
                ),
            ]);
          }),
        ),
      ),
    );
  }
}

/// Тест производительности: генерация 10 000 задач и сравнение с индексами / без
class BenchmarkPage extends StatelessWidget {
  const BenchmarkPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (c) => BenchmarkCubit(c.read<StatsRepository>()),
      child: Scaffold(
        appBar: AppBar(title: const Text('Производительность')),
        body: BlocBuilder<BenchmarkCubit, BenchmarkState>(
          builder: (context, s) {
            final cubit = context.read<BenchmarkCubit>();
            return ListView(padding: const EdgeInsets.all(16), children: [
              FilledButton.icon(
                onPressed: s.running ? null : cubit.seed,
                icon: const Icon(Icons.dataset),
                label: const Text('Сгенерировать 1000 / 100 / 10 000'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: s.running ? null : cubit.run,
                icon: const Icon(Icons.speed),
                label: const Text('Сравнить: с индексами и без'),
              ),
              if (s.running) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
              const SizedBox(height: 12),
              for (final l in s.log) Text('• $l'),
              if (s.results.isNotEmpty) ...[
                const SizedBox(height: 16),
                Table(
                  border: TableBorder.all(color: Colors.grey.shade300),
                  columnWidths: const {0: FlexColumnWidth(2)},
                  children: [
                    const TableRow(children: [
                      Padding(padding: EdgeInsets.all(6), child: Text('Запрос', style: TextStyle(fontWeight: FontWeight.bold))),
                      Padding(padding: EdgeInsets.all(6), child: Text('С индексом, мкс', style: TextStyle(fontWeight: FontWeight.bold))),
                      Padding(padding: EdgeInsets.all(6), child: Text('Без, мкс', style: TextStyle(fontWeight: FontWeight.bold))),
                    ]),
                    for (final (n, a, b) in s.results)
                      TableRow(children: [
                        Padding(padding: const EdgeInsets.all(6), child: Text(n)),
                        Padding(padding: const EdgeInsets.all(6), child: Text('$a')),
                        Padding(padding: const EdgeInsets.all(6), child: Text('$b')),
                      ]),
                  ],
                ),
              ],
            ]);
          },
        ),
      ),
    );
  }
}
