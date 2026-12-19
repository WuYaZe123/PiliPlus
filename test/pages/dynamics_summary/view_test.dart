import 'dart:async';

import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/dynamics_summary/controller.dart';
import 'package:PiliPlus/pages/dynamics_summary/view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

final _now = DateTime(2026, 12, 19, 12);

SummaryPage _emptyPage() => (items: const [], hasMore: false, offset: null);

Future<DynamicsSummaryController> _pumpPage(
  WidgetTester tester,
  SummaryFetcher fetcher,
) async {
  final controller = Get.put(
    DynamicsSummaryController(fetcher: fetcher, now: () => _now),
  );
  await tester.pumpWidget(const MaterialApp(home: DynamicsSummaryPage()));
  await tester.pumpAndSettle();
  return controller;
}

void _useShortScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(480, 240);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Finder _verticalStatusScroll() => find.byWidgetPredicate(
  (widget) =>
      widget is SingleChildScrollView &&
      widget.scrollDirection == Axis.vertical,
);

void main() {
  tearDown(Get.reset);

  testWidgets('shows range choices and a loading state', (tester) async {
    final request = Completer<LoadingState<SummaryPage>>();
    final controller = Get.put(
      DynamicsSummaryController(
        fetcher: (_) => request.future,
        now: () => _now,
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: DynamicsSummaryPage()));
    await tester.pump();

    expect(find.text('更新汇总'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('近3天'), findsOneWidget);
    expect(find.text('近7天'), findsOneWidget);
    expect(find.text('近30天'), findsOneWidget);
    expect(find.text('自定义'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(controller.selectedDays.value, 7);

    request.complete(Success(_emptyPage()));
    await tester.pumpAndSettle();
  });

  testWidgets('short error state uses scrollable HttpError without overflow', (
    tester,
  ) async {
    _useShortScreen(tester);
    await _pumpPage(
      tester,
      (_) => Future<LoadingState<SummaryPage>>.value(
        const Error('network error'),
      ),
    );

    expect(find.byType(HttpError), findsOneWidget);
    expect(find.text('network error'), findsOneWidget);
    expect(_verticalStatusScroll(), findsOneWidget);
    await tester.drag(_verticalStatusScroll(), const Offset(0, -120));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'short empty state is scrollable and can show incomplete warning',
    (
      tester,
    ) async {
      _useShortScreen(tester);
      final controller = await _pumpPage(
        tester,
        (_) => Future<LoadingState<SummaryPage>>.value(
          Success(_emptyPage()),
        ),
      );
      controller.incomplete.value = true;
      await tester.pump();

      expect(find.byType(HttpError), findsOneWidget);
      expect(find.text('汇总可能不完整，请重试'), findsOneWidget);
      expect(_verticalStatusScroll(), findsOneWidget);
      await tester.drag(_verticalStatusScroll(), const Offset(0, -120));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('consecutive custom ranges refresh the date label', (
    tester,
  ) async {
    final controller = await _pumpPage(
      tester,
      (_) async => Success(_emptyPage()),
    );

    await controller.selectCustom(
      DateTimeRange(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 2)),
    );
    await tester.pump();
    expect(find.text('2026-12-01 至 2026-12-02'), findsOneWidget);

    await controller.selectCustom(
      DateTimeRange(start: DateTime(2026, 12, 3), end: DateTime(2026, 12, 4)),
    );
    await tester.pump();

    expect(find.text('2026-12-03 至 2026-12-04'), findsOneWidget);
    expect(find.text('2026-12-01 至 2026-12-02'), findsNothing);
  });
}
