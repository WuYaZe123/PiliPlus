import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/dynamics_summary/controller.dart';
import 'package:material_ui/material_ui.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthor implements ModuleAuthorModel {
  _FakeAuthor({this.mid, this.name, this.pubTs, this.isTop});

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

final _now = DateTime(2026, 12, 19, 12);

int _ts(DateTime dateTime) => dateTime.millisecondsSinceEpoch ~/ 1000;

final _recentTs = _ts(DateTime(2026, 12, 18, 12));
final _oldTs = _ts(DateTime(2026, 12, 1));

DynamicItemModel _item(
  String id, {
  int mid = 1,
  int? pubTs,
  String name = 'UP',
  bool isTop = false,
  bool? visible,
}) {
  return DynamicItemModel.fromOpusJson(const {})
    ..idStr = id
    ..visible = visible
    ..modules.moduleAuthor = _FakeAuthor(
      mid: mid,
      name: name,
      pubTs: pubTs ?? _recentTs,
      isTop: isTop,
    );
}

SummaryPage _page(
  List<DynamicItemModel> items, {
  bool hasMore = false,
  String? offset,
}) => (items: items, hasMore: hasMore, offset: offset);

LoadingState<SummaryPage> _success(SummaryPage page) => Success(page);

DynamicsSummaryController _controller(
  SummaryFetcher fetcher, {
  Future<LoadingState<void>> Function(Object dynamicId)? removeDynamic,
}) => DynamicsSummaryController(
  fetcher: fetcher,
  now: () => _now,
  removeDynamic: removeDynamic,
);

void main() {
  test('defaults to the latest seven natural days and toggles groups', () {
    final controller = _controller(
      (_) async => _success(_page(const [])),
    );

    expect(controller.selectedDays.value, 7);
    expect(controller.range.start, DateTime(2026, 12, 13));
    expect(controller.range.end, DateTime(2026, 12, 19, 23, 59, 59, 999));

    controller.toggleGroup(42);
    expect(controller.expandedMids, contains(42));
    controller.toggleGroup(42);
    expect(controller.expandedMids, isNot(contains(42)));
  });

  test('selectCustom selects a normalized custom range and reloads', () async {
    var loads = 0;
    final controller = _controller((_) async {
      loads++;
      return _success(_page(const []));
    });

    await controller.selectCustom(
      DateTimeRange(
        start: DateTime(2026, 12, 4, 12),
        end: DateTime(2026, 12, 6, 18),
      ),
    );

    expect(loads, 1);
    expect(controller.selectedDays.value, 0);
    expect(controller.range.start, DateTime(2026, 12, 4));
    expect(controller.range.end, DateTime(2026, 12, 6, 23, 59, 59, 999));
  });

  test('an old pinned item alone cannot stop pagination', () async {
    final offsets = <String?>[];
    final controller = _controller((offset) async {
      offsets.add(offset);
      if (offset == null) {
        return _success(
          _page(
            [_item('old-top', pubTs: _oldTs, isTop: true)],
            hasMore: true,
            offset: 'next',
          ),
        );
      }
      return _success(_page([_item('recent')]));
    });

    await controller.load();

    expect(offsets, [null, 'next']);
    expect(controller.loadingState.value.data.updateCount, 1);
    expect(
      controller.loadingState.value.data.groups.single.items.single.idStr,
      'recent',
    );
    expect(controller.incomplete.value, isFalse);
  });

  test(
    'stops only when every valid non-pinned timestamp on a page is old',
    () async {
      var calls = 0;
      final controller = _controller((_) async {
        calls++;
        return _success(
          _page(
            [
              _item('old-top', pubTs: _oldTs, isTop: true),
              _item('old-normal', pubTs: _oldTs),
              _item('invalid-ts', pubTs: 0),
            ],
            hasMore: true,
            offset: 'must-not-load',
          ),
        );
      });

      await controller.load();

      expect(calls, 1);
      expect(controller.loadingState.value.data.updateCount, 0);
      expect(controller.incomplete.value, isFalse);
    },
  );

  test(
    'controller follows filtered empty pages instead of HTTP recursion',
    () async {
      final offsets = <String?>[];
      final controller = _controller((offset) async {
        offsets.add(offset);
        return _success(
          offset == null
              ? _page(const [], hasMore: true, offset: 'next')
              : _page([_item('visible-after-filter')]),
        );
      });

      await controller.load();

      expect(offsets, [null, 'next']);
      expect(controller.loadingState.value.data.updateCount, 1);
    },
  );

  test(
    'load filters invalid and out-of-range dynamics before aggregation',
    () async {
      final controller = _controller(
        (_) async => _success(
          _page([
            _item('valid'),
            _item('old', pubTs: _oldTs),
            _item('future', pubTs: _ts(DateTime(2027, 1, 1))),
            _item('invalid', pubTs: 0),
          ]),
        ),
      );

      await controller.load();

      expect(controller.loadingState.value.data.updateCount, 1);
      expect(
        controller.loadingState.value.data.groups.single.items.single.idStr,
        'valid',
      );
    },
  );

  test('a consecutive empty-page offset cycle stops as incomplete', () async {
    var calls = 0;
    final controller = _controller((_) async {
      calls++;
      return _success(
        _page(
          const [],
          hasMore: true,
          offset: 'same',
        ),
      );
    });

    await controller.load();

    expect(calls, 2);
    expect(controller.loadingState.value.data.updateCount, 0);
    expect(controller.incomplete.value, isTrue);
  });

  test('an A to B to A empty-page cycle stops as incomplete', () async {
    final offsets = <String?>[];
    final pages = [
      _page(const [], hasMore: true, offset: 'A'),
      _page(const [], hasMore: true, offset: 'B'),
      _page(const [], hasMore: true, offset: 'A'),
    ];
    final controller = _controller((offset) async {
      offsets.add(offset);
      return _success(pages[offsets.length - 1]);
    });

    await controller.load();

    expect(offsets, [null, 'A', 'B']);
    expect(controller.loadingState.value.data.updateCount, 0);
    expect(controller.incomplete.value, isTrue);
  });

  test('hasMore false stops normally even when the offset repeats', () async {
    var calls = 0;
    final controller = _controller((_) async {
      calls++;
      return _success(
        _page(
          [_item('item-$calls')],
          hasMore: calls == 1,
          offset: 'same',
        ),
      );
    });

    await controller.load();

    expect(calls, 2);
    expect(controller.loadingState.value.data.updateCount, 2);
    expect(controller.incomplete.value, isFalse);
  });

  test('a failed load can be retried', () async {
    var calls = 0;
    final controller = _controller((_) async {
      calls++;
      if (calls == 1) return const Error('network failed');
      return _success(_page([_item('after-retry')]));
    });

    await controller.load();
    expect(controller.loadingState.value, isA<Error>());

    await controller.load();
    expect(calls, 2);
    expect(controller.loadingState.value.data.updateCount, 1);
    expect(
      controller.loadingState.value.data.groups.single.items.single.idStr,
      'after-retry',
    );
  });

  test(
    'late responses from an older range cannot overwrite a newer range',
    () async {
      final requests = <Completer<LoadingState<SummaryPage>>>[];
      final controller = _controller((_) {
        final request = Completer<LoadingState<SummaryPage>>();
        requests.add(request);
        return request.future;
      });

      final oldLoad = controller.load();
      final newLoad = controller.selectPreset(3);
      expect(requests, hasLength(2));

      requests[1].complete(_success(_page([_item('new-range')])));
      await newLoad;
      requests[0].complete(_success(_page([_item('old-range')])));
      await oldLoad;

      expect(controller.selectedDays.value, 3);
      expect(
        controller.loadingState.value.data.groups.single.items.single.idStr,
        'new-range',
      );
    },
  );

  test('a response arriving after onClose is ignored', () async {
    final request = Completer<LoadingState<SummaryPage>>();
    final controller = _controller((_) => request.future);

    final load = controller.load();
    controller.onClose();
    request.complete(_success(_page([_item('late')])));
    await load;

    expect(controller.loadingState.value, isA<Loading>());
  });

  test('blocking removes by mid and index synchronously', () async {
    final controller = _controller(
      (_) async => _success(
        _page([
          _item('first', mid: 1),
          _item('second', mid: 1),
          _item('other', mid: 2),
        ]),
      ),
    );
    await controller.load();

    controller.onBlock(1, 0);

    final summary = controller.loadingState.value.data;
    expect(summary.updateCount, 2);
    expect(
      summary.groups.firstWhere((group) => group.mid == 1).items.single.idStr,
      'second',
    );
    controller.onBlock(1, 0);
    expect(summary.groups.map((group) => group.mid), isNot(contains(1)));
    expect(controller.expandedMids, isNot(contains(1)));
  });

  test('blocking records the UP mid in temporary bans', () async {
    final tempBannedList = <int>{};
    final controller = DynamicsSummaryController(
      fetcher: (_) async => _success(_page([_item('blocked')])),
      now: () => _now,
      tempBannedList: tempBannedList,
    );
    await controller.load();

    controller.onBlock(1, 0);

    expect(tempBannedList, contains(1));
  });

  test(
    'async deletion relocates its target by dynamic ID after awaiting',
    () async {
      final removal = Completer<LoadingState<void>>();
      final controller = _controller(
        (_) async => _success(
          _page([
            _item('target'),
            _item('other', pubTs: _recentTs - 1),
          ]),
        ),
        removeDynamic: (_) => removal.future,
      );
      await controller.load();
      final items = controller.loadingState.value.data.groups.single.items;

      final deleting = controller.onRemove(1, 0, 'target');
      final target = items.singleWhere((item) => item.idStr == 'target');
      items
        ..remove(target)
        ..add(target);
      removal.complete(const Success(null));
      await deleting;

      expect(items.map((item) => item.idStr), ['other']);
      expect(controller.loadingState.value.data.updateCount, 1);
    },
  );

  test(
    'async deletion from an older generation cannot mutate new data',
    () async {
      final removal = Completer<LoadingState<void>>();
      final controller = _controller(
        (_) async => _success(_page([_item('same-id')])),
        removeDynamic: (_) => removal.future,
      );
      await controller.load();

      final deleting = controller.onRemove(1, 0, 'same-id');
      await controller.selectPreset(3);
      removal.complete(const Success(null));
      await deleting;

      expect(controller.loadingState.value.data.updateCount, 1);
    },
  );

  test(
    'unfold matches exact IDs across every group rather than adjacent items',
    () async {
      final folded = _item('fold');
      folded.modules.moduleFold = ModuleFold.fromJson({
        'ids': ['target'],
        'statement': '展开',
      });
      final target = _item('target', mid: 2, visible: false);
      final decoy = _item('target-extra', mid: 2, visible: false);
      final controller = _controller(
        (_) async => _success(_page([folded, decoy, target])),
      );
      await controller.load();
      final summary = controller.loadingState.value.data;
      final foldIndex = summary.groups
          .firstWhere((group) => group.mid == 1)
          .items
          .indexWhere((item) => item.idStr == 'fold');

      controller.onUnfold(1, foldIndex);

      expect(target.visible, isTrue);
      expect(decoy.visible, isFalse);
      expect(folded.modules.moduleFold, isNull);
    },
  );
}
