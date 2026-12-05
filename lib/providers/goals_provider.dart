import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../data/local/db_helper.dart';

class SavingsGoal {
  final String id;
  final String name;
  final String emoji;
  final double target;
  final double saved;
  final DateTime? deadline;
  final DateTime createdAt;

  /// Quarter milestones already celebrated, so taking money out and putting
  /// it back doesn't pay twice.
  final List<int> celebrated;

  const SavingsGoal({
    required this.id,
    required this.name,
    required this.emoji,
    required this.target,
    this.saved = 0,
    this.deadline,
    required this.createdAt,
    this.celebrated = const [],
  });

  double get progress => target <= 0 ? 0 : (saved / target).clamp(0.0, 1.0);
  bool get done => saved >= target;

  /// How much to put away each month to make the deadline (null if none/past/done).
  double? monthlyNeeded([DateTime? at]) {
    final d = deadline;
    if (d == null || done) return null;
    final now = at ?? DateTime.now();
    final months = (d.year - now.year) * 12 + d.month - now.month + (d.day >= now.day ? 1 : 0);
    if (months <= 0) return null;
    return (target - saved) / months;
  }

  SavingsGoal copyWith({String? name, String? emoji, double? target, double? saved, DateTime? deadline, bool clearDeadline = false, List<int>? celebrated}) =>
      SavingsGoal(
        id: id,
        name: name ?? this.name,
        emoji: emoji ?? this.emoji,
        target: target ?? this.target,
        saved: saved ?? this.saved,
        deadline: clearDeadline ? null : (deadline ?? this.deadline),
        createdAt: createdAt,
        celebrated: celebrated ?? this.celebrated,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'emoji': emoji,
        'target': target,
        'saved': saved,
        'deadline': deadline?.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'celebrated': celebrated,
      };

  static SavingsGoal fromJson(Map m) => SavingsGoal(
        id: '${m['id']}',
        name: '${m['name']}',
        emoji: '${m['emoji'] ?? '🎯'}',
        target: (m['target'] as num).toDouble(),
        saved: (m['saved'] as num?)?.toDouble() ?? 0,
        deadline: m['deadline'] == null ? null : DateTime.tryParse('${m['deadline']}'),
        createdAt: DateTime.tryParse('${m['createdAt']}') ?? DateTime.now(),
        celebrated: [...((m['celebrated'] as List?) ?? const []).map((e) => (e as num).toInt())],
      );
}

/// Savings goals, kept in app_settings as 'savings_goals' (included in backups).
/// Money added here is a tally of what you've set aside; it doesn't move
/// money between accounts.
class GoalsProvider extends ChangeNotifier {
  static final GoalsProvider instance = GoalsProvider._();
  GoalsProvider._();

  List<SavingsGoal> _goals = [];
  List<SavingsGoal> get goals => List.unmodifiable(_goals);

  Future<void> load() async {
    final raw = await DbHelper.instance.getJson('savings_goals');
    _goals = raw is List ? raw.whereType<Map>().map(SavingsGoal.fromJson).toList() : [];
    notifyListeners();
  }

  Future<void> _save() async {
    await DbHelper.instance.setJson('savings_goals', _goals.map((g) => g.toJson()).toList());
    notifyListeners();
  }

  Future<void> add({required String name, required String emoji, required double target, DateTime? deadline}) async {
    _goals.add(SavingsGoal(
      id: const Uuid().v4(),
      name: name,
      emoji: emoji,
      target: target,
      deadline: deadline,
      createdAt: DateTime.now(),
    ));
    await _save();
  }

  Future<void> update(SavingsGoal goal) async {
    final i = _goals.indexWhere((g) => g.id == goal.id);
    if (i < 0) return;
    _goals[i] = goal;
    await _save();
  }

  Future<void> delete(String id) async {
    _goals.removeWhere((g) => g.id == id);
    await _save();
  }

  /// Adds (or with a negative amount, takes out) money. Returns the quarter
  /// milestones (25, 50, 75, 100) newly crossed, for Sikka to celebrate.
  Future<List<int>> contribute(String id, double amount) async {
    final i = _goals.indexWhere((g) => g.id == id);
    if (i < 0) return const [];
    final g = _goals[i];
    final saved = (g.saved + amount).clamp(0.0, double.infinity);
    final after = g.copyWith(saved: saved).progress;
    final reached = [for (final m in [25, 50, 75, 100]) if (after >= m / 100 && !g.celebrated.contains(m)) m];
    _goals[i] = g.copyWith(saved: saved, celebrated: [...g.celebrated, ...reached]);
    await _save();
    return reached;
  }
}
