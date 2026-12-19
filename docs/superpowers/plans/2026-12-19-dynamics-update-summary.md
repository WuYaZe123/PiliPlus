# Dynamics Update Summary Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在动态页增加独立的“更新汇总”页，按自然日时间范围完整扫描关注动态，并按 UP 主分组展示更新数量和明细。

**Architecture:** 使用纯 Dart 聚合模型处理时间筛选、去重、分组和排序；GetX 控制器通过可注入的分页请求函数扫描现有动态 feed，并用任务编号阻止旧请求覆盖新范围；Flutter 页面复用现有主题、头像、错误组件和 `DynamicPanel`。

**Tech Stack:** Flutter 3.50.3、Dart 3.14、GetX、Material UI、flutter_test

---

## File Structure

- Create `lib/pages/dynamics_summary/models/summary_data.dart`：时间范围、UP 主分组和纯聚合逻辑。
- Create `lib/pages/dynamics_summary/controller.dart`：分页扫描、加载状态、范围切换、展开及动态回调。
- Create `lib/pages/dynamics_summary/view.dart`：时间筛选、统计信息、分组列表和状态界面。
- Modify `lib/pages/dynamics/view.dart`：新增动态页入口，保留现有 UP 面板布局。
- Modify `lib/router/app_pages.dart`：注册 `/dynamicsSummary`。
- Create `test/pages/dynamics_summary/summary_data_test.dart`：聚合与时间边界测试。
- Create `test/pages/dynamics_summary/controller_test.dart`：分页、错误和并发测试。

### Task 1: 纯聚合模型

**Files:**
- Create: `lib/pages/dynamics_summary/models/summary_data.dart`
- Test: `test/pages/dynamics_summary/summary_data_test.dart`

- [ ] **Step 1: 写失败测试**

使用 `DynamicItemModel.fromOpusJson(const {})` 避免读取偏好存储，并用实现了所需字段的 fake author 构造输入：

```dart
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/dynamics_summary/models/summary_data.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthor implements ModuleAuthorModel {
  _FakeAuthor(this.mid, this.name, this.pubTs, {this.isTop = false});

  @override
  final int mid;
  @override
  final String name;
  @override
  final String? face = '';
  @override
  final int pubTs;
  @override
  final bool? isTop;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DynamicItemModel _item(
  String id,
  int mid,
  String name,
  DateTime publishedAt, {
  bool isTop = false,
}) {
  final item = DynamicItemModel.fromOpusJson(const {});
  item.idStr = id;
  item.modules.moduleAuthor = _FakeAuthor(
    mid,
    name,
    publishedAt.millisecondsSinceEpoch ~/ 1000,
    isTop: isTop,
  );
  return item;
}

void main() {
  final range = SummaryRange.custom(
    DateTime(2026, 12, 1),
    DateTime(2026, 12, 7, 23, 59, 59, 999),
  );

  test('包含起止边界并排除范围外或无效数据', () {
    final summary = DynamicsUpdateSummary.aggregate([
      _item('start', 1, '甲', DateTime(2026, 12, 1)),
      _item('end', 1, '甲', DateTime(2026, 12, 7, 23, 59, 59)),
      _item('early', 1, '甲', DateTime(2026, 11, 30, 23, 59, 59)),
      _item('late', 2, '乙', DateTime(2026, 12, 8)),
      DynamicItemModel.fromOpusJson(const {}),
    ], range);

    expect(summary.updateCount, 2);
    expect(summary.groups.single.items.map((e) => e.idStr), ['end', 'start']);
  });

  test('按动态 ID 去重并按最近更新时间排列 UP 主', () {
    final summary = DynamicsUpdateSummary.aggregate([
      _item('a', 1, '甲', DateTime(2026, 12, 2)),
      _item('a', 1, '甲', DateTime(2026, 12, 2)),
      _item('b', 1, '甲', DateTime(2026, 12, 3)),
      _item('c', 2, '乙', DateTime(2026, 12, 4)),
    ], range);

    expect(summary.updateCount, 3);
    expect(summary.groups.map((e) => e.mid), [2, 1]);
    expect(summary.groups[1].items.length, 2);
  });
}
```

- [ ] **Step 2: 运行测试并确认编译失败**

Run: `flutter test test/pages/dynamics_summary/summary_data_test.dart`

Expected: FAIL，提示 `summary_data.dart` 或 `SummaryRange` 不存在。

- [ ] **Step 3: 实现最小聚合模型**

```dart
import 'package:PiliPlus/models/dynamics/result.dart';

class SummaryRange {
  const SummaryRange._(this.start, this.end);

  factory SummaryRange.preset(int days, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return SummaryRange._(
      today.subtract(Duration(days: days - 1)),
      DateTime(now.year, now.month, now.day, 23, 59, 59, 999),
    );
  }

  factory SummaryRange.custom(DateTime start, DateTime end) =>
      SummaryRange._(
        DateTime(start.year, start.month, start.day),
        DateTime(end.year, end.month, end.day, 23, 59, 59, 999),
      );

  final DateTime start;
  final DateTime end;

  DateTime _dateTime(int timestamp) =>
      DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);

  bool contains(int timestamp) {
    final value = _dateTime(timestamp);
    return !value.isBefore(start) && !value.isAfter(end);
  }

  bool isBeforeStart(int timestamp) => _dateTime(timestamp).isBefore(start);
}

class UpSummaryGroup {
  UpSummaryGroup({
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
  DynamicsUpdateSummary(this.groups);

  final List<UpSummaryGroup> groups;

  int get updateCount => groups.fold(0, (sum, group) => sum + group.items.length);

  factory DynamicsUpdateSummary.aggregate(
    Iterable<DynamicItemModel> items,
    SummaryRange range,
  ) {
    final seen = <String>{};
    final grouped = <int, List<DynamicItemModel>>{};
    for (final item in items) {
      final id = item.idStr?.toString();
      final author = item.modules.moduleAuthor;
      final mid = author?.mid;
      final pubTs = author?.pubTs;
      if (id == null ||
          mid == null ||
          pubTs == null ||
          !range.contains(pubTs) ||
          !seen.add(id)) {
        continue;
      }
      grouped.putIfAbsent(mid, () => []).add(item);
    }

    final groups = grouped.entries.map((entry) {
      entry.value.sort(
        (a, b) => b.modules.moduleAuthor!.pubTs!
            .compareTo(a.modules.moduleAuthor!.pubTs!),
      );
      final author = entry.value.first.modules.moduleAuthor!;
      return UpSummaryGroup(
        mid: entry.key,
        name: author.name ?? 'UP主 ${entry.key}',
        face: author.face,
        items: entry.value,
      );
    }).toList()
      ..sort((a, b) => b.latestPubTs.compareTo(a.latestPubTs));
    return DynamicsUpdateSummary(groups);
  }
}
```

- [ ] **Step 4: 运行测试并确认通过**

Run: `flutter test test/pages/dynamics_summary/summary_data_test.dart`

Expected: PASS，2 个测试通过。

- [ ] **Step 5: 提交本任务**

```bash
git add lib/pages/dynamics_summary/models/summary_data.dart test/pages/dynamics_summary/summary_data_test.dart
git commit -m "feat: add dynamics summary aggregation"
```

### Task 2: 分页扫描与控制器状态

**Files:**
- Create: `lib/pages/dynamics_summary/controller.dart`
- Test: `test/pages/dynamics_summary/controller_test.dart`

- [ ] **Step 1: 写分页失败测试**

创建完整测试文件，使用不读取偏好存储的模型构造方式：

```dart
import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/dynamics_summary/controller.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthor implements ModuleAuthorModel {
  _FakeAuthor(this.mid, this.name, this.pubTs, {this.isTop = false});

  @override
  final int mid;
  @override
  final String name;
  @override
  final String? face = '';
  @override
  final int pubTs;
  @override
  final bool? isTop;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DynamicItemModel _item(
  String id,
  DateTime publishedAt, {
  bool isTop = false,
}) {
  final item = DynamicItemModel.fromOpusJson(const {});
  item.idStr = id;
  item.modules.moduleAuthor = _FakeAuthor(
    1,
    '甲',
    publishedAt.millisecondsSinceEpoch ~/ 1000,
    isTop: isTop,
  );
  return item;
}

void main() {
  test('忽略置顶旧动态并扫描到整页普通内容早于开始日期', () async {
    final calls = <String?>[];
    final controller = DynamicsSummaryController(
      now: () => DateTime(2026, 12, 8, 12),
      fetcher: (offset) async {
        calls.add(offset);
        return Success((
          items: offset == null
              ? [
                  _item('new', DateTime(2026, 12, 7)),
                  _item('pinned', DateTime(2026, 11, 1), isTop: true),
                ]
              : [_item('old', DateTime(2026, 11, 1))],
          hasMore: true,
          offset: offset == null ? 'next' : 'done',
        ));
      },
    );

    await controller.load();

    expect(calls, [null, 'next']);
    expect(controller.loadingState.value.data.updateCount, 1);
    expect(controller.incomplete.value, isFalse);
  });

  test('重复 offset 停止并标记结果不完整', () async {
    var calls = 0;
    final controller = DynamicsSummaryController(
      now: () => DateTime(2026, 12, 8),
      fetcher: (offset) async {
        calls++;
        return Success((
          items: [_item('new-$calls', DateTime(2026, 12, 7))],
          hasMore: true,
          offset: 'same',
        ));
      },
    );

    await controller.load();

    expect(calls, 2);
    expect(controller.incomplete.value, isTrue);
  });

  test('请求失败后可以从第一页重试', () async {
    var attempts = 0;
    final controller = DynamicsSummaryController(
      now: () => DateTime(2026, 12, 8),
      fetcher: (_) async {
        attempts++;
        if (attempts == 1) return const Error('network');
        return Success((
          items: [_item('new', DateTime(2026, 12, 7))],
          hasMore: false,
          offset: null,
        ));
      },
    );

    await controller.load();
    expect(controller.loadingState.value, isA<Error>());
    await controller.load();
    expect(controller.loadingState.value.data.updateCount, 1);
  });

  test('旧范围请求完成后不能覆盖新范围结果', () async {
    final first = Completer<LoadingState<SummaryPage>>();
    var calls = 0;
    final controller = DynamicsSummaryController(
      now: () => DateTime(2026, 12, 8),
      fetcher: (_) {
        calls++;
        if (calls == 1) return first.future;
        return Future.value(Success((
          items: [_item('second', DateTime(2026, 12, 6))],
          hasMore: false,
          offset: null,
        )));
      },
    );

    final oldLoad = controller.load();
    await controller.selectPreset(3);
    first.complete(Success((
      items: [_item('first', DateTime(2026, 12, 7))],
      hasMore: false,
      offset: null,
    )));
    await oldLoad;

    expect(controller.selectedDays.value, 3);
    final summary = controller.loadingState.value.data;
    expect(summary.updateCount, 1);
    expect(summary.groups.single.items.single.idStr, 'second');
  });
}
```

- [ ] **Step 2: 运行测试并确认编译失败**

Run: `flutter test test/pages/dynamics_summary/controller_test.dart`

Expected: FAIL，提示 `DynamicsSummaryController`、`SummaryPage` 不存在。

- [ ] **Step 3: 实现控制器**

控制器公开以下类型和接口，生产请求把 `DynamicsDataModel` 转成便于测试的 record：

```dart
typedef SummaryPage = ({
  List<DynamicItemModel> items,
  bool hasMore,
  String? offset,
});
typedef SummaryFetcher = Future<LoadingState<SummaryPage>> Function(
  String? offset,
);

class DynamicsSummaryController extends GetxController {
  DynamicsSummaryController({SummaryFetcher? fetcher, DateTime Function()? now})
    : _fetcher = fetcher ?? _fetchPage,
      _now = now ?? DateTime.now {
    range = SummaryRange.preset(7, _now());
  }

  final SummaryFetcher _fetcher;
  final DateTime Function() _now;
  final loadingState = LoadingState<DynamicsUpdateSummary>.loading().obs;
  final selectedDays = 7.obs;
  final incomplete = false.obs;
  final expandedMids = <int>{}.obs;
  late SummaryRange range;
  int _generation = 0;

  static Future<LoadingState<SummaryPage>> _fetchPage(String? offset) async {
    final result = await DynamicsHttp.followDynamic(offset: offset);
    if (result case Success(:final response)) {
      return Success((
        items: response.items ?? const [],
        hasMore: response.hasMore == true,
        offset: response.offset,
      ));
    }
    final error = result as Error;
    return Error(error.errMsg, code: error.code);
  }

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> selectPreset(int days) {
    selectedDays.value = days;
    range = SummaryRange.preset(days, _now());
    return load();
  }

  Future<void> selectCustom(DateTime start, DateTime end) {
    selectedDays.value = 0;
    range = SummaryRange.custom(start, end);
    return load();
  }

  Future<void> load() async {
    final generation = ++_generation;
    loadingState.value = LoadingState.loading();
    incomplete.value = false;
    expandedMids.clear();
    final collected = <DynamicItemModel>[];
    String? offset;

    while (true) {
      final result = await _fetcher(offset);
      if (generation != _generation) return;
      if (result case Error(:final errMsg, :final code)) {
        loadingState.value = Error(errMsg, code: code);
        return;
      }
      final page = (result as Success<SummaryPage>).response;
      collected.addAll(page.items);
      final reachedStart = _allRegularItemsBeforeStart(page.items);
      final nextOffset = page.offset;
      if (reachedStart || !page.hasMore) break;
      if (nextOffset == null || nextOffset.isEmpty || nextOffset == offset) {
        incomplete.value = true;
        break;
      }
      offset = nextOffset;
    }

    if (generation == _generation) {
      loadingState.value = Success(
        DynamicsUpdateSummary.aggregate(collected, range),
      );
    }
  }

  bool _allRegularItemsBeforeStart(List<DynamicItemModel> items) {
    var hasTimestamp = false;
    for (final item in items) {
      final author = item.modules.moduleAuthor;
      if (author?.isTop == true || author?.pubTs == null) continue;
      hasTimestamp = true;
      if (!range.isBeforeStart(author!.pubTs!)) return false;
    }
    return hasTimestamp;
  }

  void toggleGroup(int mid, bool expanded) {
    expanded ? expandedMids.add(mid) : expandedMids.remove(mid);
  }

  @override
  void onClose() {
    _generation++;
    super.onClose();
  }
}
```

- [ ] **Step 4: 添加本地动态回调**

在控制器内加入以下具体实现；`firstWhere` 的 `mid` 和列表 `index` 均来自当前分组卡片回调：

```dart
DynamicsUpdateSummary get _summary => loadingState.value.data;

void _removeAt(int mid, int index) {
  final summary = _summary;
  final group = summary.groups.firstWhere((group) => group.mid == mid);
  group.items.removeAt(index);
  if (group.items.isEmpty) {
    summary.groups.remove(group);
    expandedMids.remove(mid);
  }
  summary.groups.sort((a, b) => b.latestPubTs.compareTo(a.latestPubTs));
  loadingState.refresh();
}

void onBlock(int mid, int index) => _removeAt(mid, index);

Future<void> onRemove(int mid, int index, Object dynamicId) async {
  final res = await MsgHttp.removeDynamic(dynIdStr: dynamicId);
  if (res.isSuccess) {
    _removeAt(mid, index);
    SmartDialog.showToast('删除成功');
  } else {
    res.toast();
  }
}

void onUnfold(int mid, int index) {
  final items = _summary.groups
      .firstWhere((group) => group.mid == mid)
      .items;
  final item = items[index];
  final ids = item.modules.moduleFold?.ids;
  if (ids == null) return;
  final end = index + ids.length + 1;
  for (var i = index + 1; i < end; i++) {
    items[i].visible = true;
  }
  item.modules.moduleFold = null;
  loadingState.refresh();
}
```

- [ ] **Step 5: 运行聚合和控制器测试**

Run: `flutter test test/pages/dynamics_summary`

Expected: PASS，覆盖时间边界、分页停止、重复 offset、错误重试和旧任务隔离。

- [ ] **Step 6: 提交本任务**

```bash
git add lib/pages/dynamics_summary/controller.dart test/pages/dynamics_summary
git commit -m "feat: add dynamics summary pagination"
```

### Task 3: 汇总页 UI

**Files:**
- Create: `lib/pages/dynamics_summary/view.dart`

- [ ] **Step 1: 实现页面骨架与时间选择**

创建 `DynamicsSummaryPage`，通过 `Get.putOrFind(DynamicsSummaryController.new)` 获取控制器。AppBar 标题为“更新汇总”。时间栏使用横向 `SingleChildScrollView` 和 `ChoiceChip`，选项值为 `{1: '今天', 3: '近 3 天', 7: '近 7 天', 30: '近 30 天'}`；`selectedDays == 0` 时自定义 chip 显示 `yyyy-MM-dd 至 yyyy-MM-dd`。

自定义选择调用：

```dart
Future<void> _selectCustomRange(BuildContext context) async {
  final controller = this.controller;
  final picked = await showDateRangePicker(
    context: context,
    initialDateRange: DateTimeRange(
      start: controller.range.start,
      end: controller.range.end,
    ),
    firstDate: DateTime(2009, 6, 26),
    lastDate: DateTime.now(),
  );
  if (picked != null) {
    await controller.selectCustom(picked.start, picked.end);
  }
}
```

- [ ] **Step 2: 实现加载、错误、空结果与成功列表**

`Obx` 中按 `LoadingState` 分支：

```dart
Widget _buildBody(LoadingState<DynamicsUpdateSummary> state) => switch (state) {
  Loading() => const Center(child: CircularProgressIndicator()),
  Error(:final errMsg) => HttpError(
    isSliver: false,
    errMsg: errMsg,
    onReload: controller.load,
  ),
  Success(:final response) when response.groups.isEmpty => HttpError(
    isSliver: false,
    errMsg: '该时间段暂无更新',
    onReload: controller.load,
  ),
  Success(:final response) => _buildSummaryList(response),
};
```

成功列表使用以下实现，统计和异常提示保持在分组列表顶部：

```dart
Widget _buildSummaryList(DynamicsUpdateSummary summary) {
  return ListView(
    padding: const EdgeInsets.only(bottom: 100),
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text(
          '${summary.groups.length} 位 UP 主 · ${summary.updateCount} 条更新',
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
      if (controller.incomplete.value)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(
            '动态分页异常，当前结果可能不完整',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      for (final group in summary.groups) _buildGroup(group),
    ],
  );
}
```

- [ ] **Step 3: 实现 UP 主分组及动态明细**

每个分组使用 `Card` + `ExpansionTile`，完整分组组件如下：

```dart
Widget _buildGroup(UpSummaryGroup group) {
  return Card(
    margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      key: PageStorageKey(group.mid),
      initiallyExpanded: controller.expandedMids.contains(group.mid),
      onExpansionChanged: (expanded) =>
          controller.toggleGroup(group.mid, expanded),
      leading: NetworkImgLayer(
        width: 38,
        height: 38,
        src: group.face,
        type: ImageType.avatar,
      ),
      title: Text(group.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${group.items.length} 条更新 · 最近 '
        '${DateFormatUtils.format(group.latestPubTs)}',
      ),
      children: [
        for (final (index, item) in group.items.indexed)
          DynamicPanel(
            item: item,
            onRemove: (id) => controller.onRemove(group.mid, index, id),
            onBlock: () => controller.onBlock(group.mid, index),
            onUnfold: () => controller.onUnfold(group.mid, index),
          ),
      ],
    ),
  );
}
```

`ImageType` 来自现有 `models/common/image_type.dart`。不新增依赖、硬编码主题色或重复实现动态卡片。

- [ ] **Step 4: 格式化并静态检查**

Run: `dart format lib/pages/dynamics_summary`

Run: `flutter analyze lib/pages/dynamics_summary`

Expected: 无新增错误或警告。

- [ ] **Step 5: 提交本任务**

```bash
git add lib/pages/dynamics_summary/view.dart lib/pages/dynamics_summary/controller.dart
git commit -m "feat: add dynamics update summary page"
```

### Task 4: 动态页入口和路由

**Files:**
- Modify: `lib/pages/dynamics/view.dart`
- Modify: `lib/router/app_pages.dart`

- [ ] **Step 1: 注册路由**

导入 `package:PiliPlus/pages/dynamics_summary/view.dart`，并在 `/dynamics` 后注册：

```dart
GetPage(name: '/dynamicsSummary', page: () => const DynamicsSummaryPage()),
```

- [ ] **Step 2: 添加原风格入口**

在 `_DynamicsPageState` 添加以下按钮和默认操作区：

```dart
Widget _summaryBtn(ColorScheme colorScheme) => SizedBox.square(
  dimension: 34,
  child: IconButton(
    tooltip: '更新汇总',
    style: ButtonStyle(
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      backgroundColor: WidgetStatePropertyAll(
        colorScheme.secondaryContainer,
      ),
    ),
    onPressed: () => Get.toNamed('/dynamicsSummary'),
    icon: Icon(
      Icons.insights_outlined,
      size: 18,
      color: colorScheme.onSecondaryContainer,
    ),
  ),
);

Widget _defaultActions(ColorScheme colorScheme) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    _summaryBtn(colorScheme),
    _createDynamicBtn(colorScheme),
  ],
);
```

将顶部、左右固定和左侧抽屉分支的 `actions` 设为 `_defaultActions(colorScheme)`。右侧抽屉分支保留 `actions = const EndDrawerButton()`，并设置：

```dart
leading = Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    _createDynamicBtn(colorScheme, isRight: false),
    _summaryBtn(colorScheme),
  ],
);
```

不得修改 `TabBar`、UP 面板或 tabController 行为。

- [ ] **Step 3: 静态检查入口与路由**

Run: `dart format lib/pages/dynamics/view.dart lib/router/app_pages.dart`

Run: `flutter analyze lib/pages/dynamics/view.dart lib/router/app_pages.dart`

Expected: 无新增错误或警告。

- [ ] **Step 4: 提交本任务**

```bash
git add lib/pages/dynamics/view.dart lib/router/app_pages.dart
git commit -m "feat: link dynamics update summary"
```

### Task 5: 最终回归验证

**Files:**
- Verify: `lib/pages/dynamics_summary/**`
- Verify: `lib/pages/dynamics/view.dart`
- Verify: `lib/router/app_pages.dart`
- Verify: `test/pages/dynamics_summary/**`

- [ ] **Step 1: 检查格式差异**

Run: `dart format --output=none --set-exit-if-changed lib/pages/dynamics_summary lib/pages/dynamics/view.dart lib/router/app_pages.dart test/pages/dynamics_summary`

Expected: 退出码 0，无待格式化文件。

- [ ] **Step 2: 运行新增测试和现有完整测试**

Run: `flutter test test/pages/dynamics_summary`

Run: `flutter test`

Expected: 所有测试通过；若 Flutter SDK 不可用，明确记录环境阻塞，不声称测试通过。

- [ ] **Step 3: 运行静态分析**

Run: `flutter analyze`

Expected: 无本次改动引入的错误或警告。区分既有问题与新增问题。

- [ ] **Step 4: 浏览器或设备交互检查**

在可运行的 Flutter 设备上依次检查：入口在五种 UP 面板位置可见、默认近 7 天、四个快捷范围、自定义起止日期、统计数字、UP 主排序、展开动态详情、无更新、失败重试和返回原动态页。若当前环境无法启动应用，记录未执行，不伪造视觉验证结果。

- [ ] **Step 5: 检查最终差异**

Run: `git diff --check && git status --short`

Expected: 无空白错误，仅包含本功能及已确认设计/计划文件。总结实现、验证结果和任何未解决的环境限制。
