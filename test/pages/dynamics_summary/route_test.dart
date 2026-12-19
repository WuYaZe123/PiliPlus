import 'package:PiliPlus/pages/dynamics_summary/view.dart';
import 'package:PiliPlus/router/app_pages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('registers the dynamics summary route with its page builder', () {
    final route = Routes.getPages.singleWhere(
      (route) => route.name == '/dynamicsSummary',
    );

    expect(route.page, isNotNull);
    expect(route.page(), isA<DynamicsSummaryPage>());
  });
}
