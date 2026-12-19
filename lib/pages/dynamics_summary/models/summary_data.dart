import 'package:PiliPlus/models/dynamics/result.dart';

class SummaryRange {
  const SummaryRange._(this.start, this.end);

  factory SummaryRange.preset(int days, DateTime now) {
    assert(days > 0);
    final localNow = now.toLocal();
    final today = DateTime(localNow.year, localNow.month, localNow.day);
    return SummaryRange._(
      DateTime(today.year, today.month, today.day - days + 1),
      _endOfDay(today),
    );
  }

  factory SummaryRange.custom(DateTime start, DateTime end) {
    final localStart = start.toLocal();
    final localEnd = end.toLocal();
    return SummaryRange._(
      DateTime(localStart.year, localStart.month, localStart.day),
      _endOfDay(localEnd),
    );
  }

  final DateTime start;
  final DateTime end;

  static DateTime _endOfDay(DateTime date) =>
      DateTime(date.year, date.month, date.day, 23, 59, 59, 999);

  int get startTs => start.millisecondsSinceEpoch ~/ 1000;

  int get endTs => end.millisecondsSinceEpoch ~/ 1000;

  bool contains(int pubTs) => pubTs >= startTs && pubTs <= endTs;

  bool isBeforeStart(int pubTs) => pubTs < startTs;
}

class UpSummaryGroup {
  const UpSummaryGroup({
    required this.mid,
    required this.name,
    required this.face,
    required this.items,
  });

  final int mid;
  final String name;
  final String? face;
  final List<DynamicItemModel> items;

  int get latestPubTs => items.first.modules.moduleAuthor!.pubTs!;
}

class DynamicsUpdateSummary {
  const DynamicsUpdateSummary(this.groups);

  factory DynamicsUpdateSummary.aggregate(
    Iterable<DynamicItemModel> items,
    SummaryRange range,
  ) {
    final groups = <int, UpSummaryGroup>{};
    final dynamicIds = <String>{};

    for (final item in items) {
      final author = item.modules.moduleAuthor;
      final mid = author?.mid;
      final pubTs = author?.pubTs;
      final dynamicId = _validDynamicId(item.idStr);
      if (dynamicId == null ||
          mid == null ||
          mid <= 0 ||
          pubTs == null ||
          pubTs <= 0 ||
          !range.contains(pubTs) ||
          !dynamicIds.add(dynamicId)) {
        continue;
      }

      final name = author!.name?.trim();
      groups
          .putIfAbsent(
            mid,
            () => UpSummaryGroup(
              mid: mid,
              name: name?.isNotEmpty == true ? name! : 'UP主$mid',
              face: author.face,
              items: <DynamicItemModel>[],
            ),
          )
          .items
          .add(item);
    }

    final sortedGroups = groups.values.toList();
    for (final group in sortedGroups) {
      group.items.sort(
        (a, b) => b.modules.moduleAuthor!.pubTs!.compareTo(
          a.modules.moduleAuthor!.pubTs!,
        ),
      );
    }
    sortedGroups.sort((a, b) => b.latestPubTs.compareTo(a.latestPubTs));
    return DynamicsUpdateSummary(sortedGroups);
  }

  final List<UpSummaryGroup> groups;

  int get updateCount => groups.fold(
    0,
    (count, group) => count + group.items.length,
  );

  static String? _validDynamicId(dynamic id) {
    if (id == null) return null;
    final value = id.toString().trim();
    if (value.isEmpty) return null;
    final numericValue = num.tryParse(value);
    if (numericValue != null && numericValue <= 0) return null;
    return value;
  }
}
