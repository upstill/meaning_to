import 'package:flutter_test/flutter_test.dart';
import 'package:meaning_to/models/task.dart';

void main() {
  Map<String, dynamic> row([Map<String, dynamic> extra = const {}]) => {
        'id': 1,
        'category_id': 7,
        'headline': 'Watch it',
        'owner_id': 'u',
        'created_at': '2026-01-01T00:00:00Z',
        'suggestible_at': '2026-01-01T00:00:00Z',
        'shared': true,
        'synopsis': 'syn',
        ...extra,
      };

  test('fromJson defaults priority to neutral and hitCount to 0', () {
    final t = Task.fromJson(row());
    expect(t.priority, Task.kNeutralPriority);
    expect(t.hitCount, 0);
  });

  test('fromJson reads and clamps priority', () {
    expect(Task.fromJson(row({'priority': 4, 'hit_count': 2})).priority, 4);
    expect(Task.fromJson(row({'priority': 9})).priority, Task.kMaxPriority);
    expect(Task.fromJson(row({'priority': -3})).priority, Task.kMinPriority);
  });

  test('copyWith preserves priority, hitCount, shared and synopsis', () {
    final t = Task.fromJson(row({'priority': 5, 'hit_count': 2}));
    final d = t.copyWith(finished: true, dirty: true);
    expect(d.priority, 5);
    expect(d.hitCount, 2);
    expect(d.shared, isTrue);
    expect(d.synopsis, 'syn');
    expect(d.markClean().priority, 5);
  });

  test('copyWith can clear suggestibleAt', () {
    final t = Task.fromJson(row());
    expect(t.copyWith(clearSuggestibleAt: true).suggestibleAt, isNull);
  });
}
