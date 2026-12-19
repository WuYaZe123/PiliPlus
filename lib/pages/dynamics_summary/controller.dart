import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/dynamics_summary/models/summary_data.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' show DateTimeRange;

typedef SummaryPage = ({
  List<DynamicItemModel> items,
  bool hasMore,
  String? offset,
});

typedef SummaryFetcher = Future<LoadingState<SummaryPage>> Function(
  String? offset,
);

typedef SummaryRemoveDynamic = Future<LoadingState<void>> Function(
  Object dynamicId,
);

class DynamicsSummaryController extends GetxController {
  DynamicsSummaryController({
    SummaryFetcher? fetcher,
    DateTime Function()? now,
    SummaryRemoveDynamic? removeDynamic,
    Set<int>? tempBannedList,
  }) : _now = now ?? DateTime.now,
       _removeDynamic = removeDynamic ?? _removeFollowDynamic,
       _tempBannedList =
           tempBannedList ??
           (Get.isRegistered<DynamicsController>()
               ? Get.find<DynamicsController>().tempBannedList
               : <int>{}) {
    _fetcher = fetcher ?? _fetchFollowDynamic;
    range = SummaryRange.preset(7, _now());
  }

  late final SummaryFetcher _fetcher;
  final DateTime Function() _now;
  final SummaryRemoveDynamic _removeDynamic;
  final Set<int> _tempBannedList;

  final loadingState = LoadingState<DynamicsUpdateSummary>.loading().obs;
  final selectedDays = 7.obs;
  final incomplete = false.obs;
  final expandedMids = <int>{}.obs;
  late SummaryRange range;

  int _generation = 0;

  DateTime get now => _now();

  Future<LoadingState<SummaryPage>> _fetchFollowDynamic(String? offset) async {
    final result = await DynamicsHttp.followDynamic(
      offset: offset,
      tempBannedList: _tempBannedList,
      allowRecursion: false,
    );
    return switch (result) {
      Success(:final response) => Success(
        (
          items: response.items ?? const <DynamicItemModel>[],
          hasMore: response.hasMore == true,
          offset: response.offset,
        ),
      ),
      Error(:final errMsg, :final code) => Error(errMsg, code: code),
      Loading() => LoadingState.loading(),
    };
  }

  static Future<LoadingState<void>> _removeFollowDynamic(Object dynamicId) =>
      MsgHttp.removeDynamic(dynIdStr: dynamicId);

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> selectPreset(int days) {
    assert(days > 0);
    selectedDays.value = days;
    range = SummaryRange.preset(days, _now());
    return load();
  }

  Future<void> selectCustom(DateTimeRange customRange) {
    selectedDays.value = 0;
    range = SummaryRange.custom(customRange.start, customRange.end);
    selectedDays.refresh();
    return load();
  }

  Future<void> load() async {
    if (isClosed) return;
    final generation = ++_generation;
    final currentRange = range;
    final collectedItems = <DynamicItemModel>[];
    final usedOffsets = <String?>{};
    String? offset;

    loadingState.value = LoadingState.loading();
    incomplete.value = false;
    expandedMids.clear();

    while (_isCurrent(generation)) {
      if (!usedOffsets.add(offset)) {
        incomplete.value = true;
        break;
      }

      final result = await _fetcher(offset);
      if (!_isCurrent(generation)) return;
      if (result case Error(:final errMsg, :final code)) {
        loadingState.value = Error(errMsg, code: code);
        return;
      }
      if (result is! Success<SummaryPage>) return;

      final page = result.response;
      collectedItems.addAll(page.items);
      if (_isPageBeforeStart(page.items, currentRange) || !page.hasMore) {
        break;
      }
      offset = page.offset;
    }

    if (_isCurrent(generation)) {
      loadingState.value = Success(
        DynamicsUpdateSummary.aggregate(collectedItems, currentRange),
      );
    }
  }

  static bool _isPageBeforeStart(
    List<DynamicItemModel> items,
    SummaryRange range,
  ) {
    var hasValidNonTopTimestamp = false;
    for (final item in items) {
      final author = item.modules.moduleAuthor;
      final pubTs = author?.pubTs;
      if (author?.isTop == true || pubTs == null || pubTs <= 0) continue;
      hasValidNonTopTimestamp = true;
      if (!range.isBeforeStart(pubTs)) return false;
    }
    return hasValidNonTopTimestamp;
  }

  void toggleGroup(int mid) {
    if (!expandedMids.add(mid)) {
      expandedMids.remove(mid);
    }
  }

  void onBlock(int mid, int index) {
    final summary = loadingState.value.dataOrNull;
    if (summary == null) return;
    final groupIndex = summary.groups.indexWhere((group) => group.mid == mid);
    if (groupIndex < 0) return;
    final group = summary.groups[groupIndex];
    if (index < 0 || index >= group.items.length) return;

    _tempBannedList.add(mid);
    group.items.removeAt(index);
    if (group.items.isEmpty) {
      summary.groups.removeAt(groupIndex);
      expandedMids.remove(mid);
    }
    loadingState.refresh();
  }

  Future<void> onRemove(int mid, int index, dynamic dynamicId) async {
    final generation = _generation;
    final result = await _removeDynamic(dynamicId as Object);
    if (!_isCurrent(generation)) return;
    if (!result.isSuccess) {
      result.toast();
      return;
    }

    final summary = loadingState.value.dataOrNull;
    if (summary == null) return;
    for (final group in summary.groups) {
      final targetIndex = group.items.indexWhere(
        (item) => item.idStr == dynamicId,
      );
      if (targetIndex < 0) continue;
      group.items.removeAt(targetIndex);
      if (group.items.isEmpty) {
        summary.groups.remove(group);
        expandedMids.remove(group.mid);
      }
      loadingState.refresh();
      return;
    }
  }

  void onUnfold(int mid, int index) {
    final summary = loadingState.value.dataOrNull;
    if (summary == null) return;
    final group = summary.groups.where((group) => group.mid == mid).firstOrNull;
    if (group == null || index < 0 || index >= group.items.length) return;

    final foldedItem = group.items[index];
    final ids = foldedItem.modules.moduleFold?.ids;
    if (ids == null) return;
    final foldedIds = ids.toSet();
    for (final group in summary.groups) {
      for (final item in group.items) {
        if (foldedIds.contains(item.idStr?.toString())) {
          item.visible = true;
        }
      }
    }
    foldedItem.modules.moduleFold = null;
    loadingState.refresh();
  }

  bool _isCurrent(int generation) => !isClosed && generation == _generation;

  @override
  void onClose() {
    _generation++;
    super.onClose();
  }
}
