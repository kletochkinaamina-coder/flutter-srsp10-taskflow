import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../database/app_database.dart';
import '../models/models.dart';
import '../repositories/stats_repository.dart';
import '../repositories/task_repository.dart';

/// Состояние загрузки потока данных
class DataState<T> {
  const DataState({this.data, this.error, this.loading = true});

  final T? data;
  final String? error;
  final bool loading;
}

/// Универсальный Cubit: подписывается на Stream из репозитория (Drift watch)
/// и автоматически обновляет экран при изменении данных в БД.
class StreamCubit<T> extends Cubit<DataState<T>> {
  StreamCubit(Stream<T> stream) : super(DataState<T>()) {
    _sub = stream.listen(
      (d) => emit(DataState<T>(data: d, loading: false)),
      onError: (Object e) => emit(DataState<T>(error: e.toString(), loading: false)),
    );
  }

  late final StreamSubscription<T> _sub;

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}

/// Текущий пользователь, от имени которого выполняются действия
class CurrentUserCubit extends Cubit<UserRow?> {
  CurrentUserCubit() : super(null);

  void select(UserRow? user) => emit(user);
}

/// Список задач: поиск, фильтры, сортировка, пагинация
class TaskListState {
  const TaskListState({
    this.query = const TaskQuery(),
    this.items = const [],
    this.total = 0,
    this.limit = TaskListCubit.pageSize,
    this.loading = true,
  });

  final TaskQuery query;
  final List<TaskItem> items;
  final int total;
  final int limit;
  final bool loading;

  bool get hasMore => items.length < total;

  TaskListState copyWith({TaskQuery? query, List<TaskItem>? items, int? total, int? limit, bool? loading}) =>
      TaskListState(
        query: query ?? this.query,
        items: items ?? this.items,
        total: total ?? this.total,
        limit: limit ?? this.limit,
        loading: loading ?? this.loading,
      );
}

class TaskListCubit extends Cubit<TaskListState> {
  TaskListCubit(this.repo, {TaskQuery initial = const TaskQuery()})
      : super(TaskListState(query: initial)) {
    _subscribe();
  }

  static const pageSize = 20;

  final TaskRepository repo;
  StreamSubscription<List<TaskItem>>? _items;
  StreamSubscription<int>? _count;

  void _subscribe() {
    _items?.cancel();
    _count?.cancel();
    _items = repo.watchTasks(state.query, limit: state.limit).listen((list) {
      emit(state.copyWith(items: list, loading: false));
    });
    _count = repo.watchCount(state.query).listen((c) => emit(state.copyWith(total: c)));
  }

  void setQuery(TaskQuery q) {
    emit(state.copyWith(query: q, limit: pageSize, loading: true));
    _subscribe();
  }

  /// Следующая страница
  void loadMore() {
    if (!state.hasMore) return;
    emit(state.copyWith(limit: state.limit + pageSize));
    _subscribe();
  }

  @override
  Future<void> close() {
    _items?.cancel();
    _count?.cancel();
    return super.close();
  }
}

/// Статистика (пересчитывается при каждом изменении таблиц)
class DashboardCubit extends StreamCubit<DashboardStats> {
  DashboardCubit(StatsRepository repo) : super(repo.watch());
}

/// Тест производительности
class BenchmarkState {
  const BenchmarkState({this.running = false, this.log = const [], this.results = const []});

  final bool running;
  final List<String> log;
  final List<(String, int, int)> results;
}

class BenchmarkCubit extends Cubit<BenchmarkState> {
  BenchmarkCubit(this.repo) : super(const BenchmarkState());

  final StatsRepository repo;

  Future<void> seed() async {
    emit(BenchmarkState(running: true, log: [...state.log, 'Генерация: 1000 пользователей, 100 проектов, 10000 задач...'], results: state.results));
    final sw = Stopwatch()..start();
    try {
      await repo.seedLarge();
      emit(BenchmarkState(log: [...state.log, 'Готово за ${sw.elapsed.inSeconds} с'], results: state.results));
    } catch (e) {
      emit(BenchmarkState(log: [...state.log, 'Ошибка: $e'], results: state.results));
    }
  }

  Future<void> run() async {
    emit(BenchmarkState(running: true, log: [...state.log, 'Замер запросов с индексами и без...'], results: state.results));
    final r = await repo.benchmark();
    emit(BenchmarkState(log: [...state.log, 'Замер завершён'], results: r));
  }
}
