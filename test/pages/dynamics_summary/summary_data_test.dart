import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/dynamics_summary/models/summary_data.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthor implements ModuleAuthorModel {
  _FakeAuthor({
    this.mid,
    this.name,
    this.face,
    this.pubTs,
    this.isTop,
  });

  @override
  int? mid;

  @override
  String? name;

  @override
  String? face;

  @override
  int? pubTs;

  @override
  bool? isTop;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DynamicItemModel _item(
  Object? id, {
  int? mid = 1,
  int? pubTs = 1,
  String? name = 'UP',
  String? face,
  bool? isTop,
}) {
  return DynamicItemModel.fromOpusJson(const {})
    ..idStr = id
    ..modules.moduleAuthor = _FakeAuthor(
      mid: mid,
      name: name,
      face: face,
      pubTs: pubTs,
      isTop: isTop,
    );
}

int _ts(DateTime dateTime) => dateTime.millisecondsSinceEpoch ~/ 1000;

void main() {
  group('SummaryRange', () {
    test('preset uses local natural days and closed Unix-second bounds', () {
      final range = SummaryRange.preset(
        7,
        DateTime(2026, 12, 19, 15, 20, 30),
      );

      expect(range.start, DateTime(2026, 12, 13));
      expect(range.end, DateTime(2026, 12, 19, 23, 59, 59, 999));
      expect(range.contains(_ts(range.start)), isTrue);
      expect(range.contains(_ts(range.end)), isTrue);
      expect(range.contains(_ts(range.start) - 1), isFalse);
      expect(range.contains(_ts(range.end) + 1), isFalse);
      expect(range.isBeforeStart(_ts(range.start) - 1), isTrue);
      expect(range.isBeforeStart(_ts(range.start)), isFalse);
    });

    test('custom normalizes both dates to natural-day boundaries', () {
      final range = SummaryRange.custom(
        DateTime(2026, 12, 5, 23, 30),
        DateTime(2026, 12, 7, 1, 15),
      );

      expect(range.start, DateTime(2026, 12, 5));
      expect(range.end, DateTime(2026, 12, 7, 23, 59, 59, 999));
    });
  });

  group('DynamicsUpdateSummary.aggregate', () {
    test(
      'filters invalid and out-of-range items and globally deduplicates IDs',
      () {
        final range = SummaryRange.custom(
          DateTime(2026, 12, 1),
          DateTime(2026, 12, 31),
        );
        final validTs = _ts(DateTime(2026, 12, 10));
        final items = [
          _item('valid', mid: 1, pubTs: validTs),
          _item('valid', mid: 2, pubTs: validTs + 1),
          _item(42, mid: 1, pubTs: validTs),
          _item('42', mid: 2, pubTs: validTs),
          _item(null, mid: 1, pubTs: validTs),
          _item('', mid: 1, pubTs: validTs),
          _item(0, mid: 1, pubTs: validTs),
          _item('mid-null', mid: null, pubTs: validTs),
          _item('mid-zero', mid: 0, pubTs: validTs),
          _item('ts-null', mid: 1, pubTs: null),
          _item('ts-zero', mid: 1, pubTs: 0),
          _item('before', mid: 1, pubTs: _ts(range.start) - 1),
          _item('after', mid: 1, pubTs: _ts(range.end) + 1),
        ];

        final summary = DynamicsUpdateSummary.aggregate(items, range);

        expect(summary.updateCount, 2);
        expect(
          summary.groups
              .expand((group) => group.items)
              .map((item) => item.idStr),
          unorderedEquals(['valid', 42]),
        );
      },
    );

    test(
      'sorts groups and their items by latest pubTs and falls back empty names',
      () {
        final range = SummaryRange.custom(
          DateTime(2026, 12, 1),
          DateTime(2026, 12, 31),
        );
        final dec2 = _ts(DateTime(2026, 12, 2));
        final dec3 = _ts(DateTime(2026, 12, 3));
        final dec5 = _ts(DateTime(2026, 12, 5));
        final dec6 = _ts(DateTime(2026, 12, 6));
        final summary = DynamicsUpdateSummary.aggregate([
          _item(
            'm2-old',
            mid: 2,
            pubTs: dec3,
            name: '   ',
            face: 'face-2',
          ),
          _item('m1-old', mid: 1, pubTs: dec2, name: 'Alice'),
          _item('m2-new', mid: 2, pubTs: dec6, name: ''),
          _item('m1-new', mid: 1, pubTs: dec5, name: 'Alice'),
        ], range);

        expect(summary.updateCount, 4);
        expect(summary.groups.map((group) => group.mid), [2, 1]);
        expect(summary.groups.first.name, 'UP主2');
        expect(summary.groups.first.face, 'face-2');
        expect(summary.groups.first.latestPubTs, dec6);
        expect(
          summary.groups.first.items.map((item) => item.idStr),
          ['m2-new', 'm2-old'],
        );
        expect(
          summary.groups.last.items.map((item) => item.idStr),
          ['m1-new', 'm1-old'],
        );
      },
    );
  });
}
