import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'database/app_database.dart';
import 'repositories/project_repository.dart';
import 'repositories/stats_repository.dart';
import 'repositories/task_repository.dart';
import 'repositories/user_repository.dart';
import 'state/cubits.dart';
import 'ui/common.dart';
import 'ui/other_pages.dart';
import 'ui/projects_page.dart';
import 'ui/task_form.dart';
import 'ui/tasks_view.dart';
import 'ui/users_page.dart';

void main() {
  final db = AppDatabase.open();
  runApp(TaskFlowApp(db: db));
}

class TaskFlowApp extends StatelessWidget {
  const TaskFlowApp({super.key, required this.db});

  final AppDatabase db;

  @override
  Widget build(BuildContext context) {
    // Database -> Repository -> State (Cubit) -> Presentation
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider(create: (_) => UserRepository(db)),
        RepositoryProvider(create: (_) => ProjectRepository(db)),
        RepositoryProvider(create: (_) => TaskRepository(db)),
        RepositoryProvider(create: (_) => StatsRepository(db)),
      ],
      child: BlocProvider(
        create: (_) => CurrentUserCubit(),
        child: MaterialApp(
          title: 'TaskFlow',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
          home: const HomePage(),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;

  static const _titles = ['Проекты', 'Задачи', 'Пользователи', 'Статистика'];

  Future<void> _chooseMe() async {
    final users = await context.read<UserRepository>().getAll();
    if (!mounted) return;
    final u = await pickUser(context, users, title: 'Работать от имени');
    if (u != null && mounted) context.read<CurrentUserCubit>().select(u);
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<CurrentUserCubit>().state;
    return Scaffold(
      appBar: AppBar(
        title: Text('TaskFlow · ${_titles[_tab]}'),
        actions: [
          TextButton.icon(
            onPressed: _chooseMe,
            icon: const Icon(Icons.account_circle),
            label: Text(me?.name ?? 'Кто я?'),
          ),
          PopupMenuButton<int>(
            onSelected: (v) => Navigator.push(context,
                MaterialPageRoute(builder: (_) => v == 0 ? const TrashPage() : const BenchmarkPage())),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: Text('Корзина')),
              PopupMenuItem(value: 1, child: Text('Тест производительности')),
            ],
          ),
        ],
      ),
      body: IndexedStack(index: _tab, children: [
        const ProjectsPage(),
        Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'tasks',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TaskFormPage())),
            icon: const Icon(Icons.add_task),
            label: const Text('Задача'),
          ),
          body: const TasksView(),
        ),
        const UsersPage(),
        const DashboardPage(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.folder_outlined), label: 'Проекты'),
          NavigationDestination(icon: Icon(Icons.checklist), label: 'Задачи'),
          NavigationDestination(icon: Icon(Icons.people_outline), label: 'Люди'),
          NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Статистика'),
        ],
      ),
    );
  }
}
