import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/View/GroovkinUser/searchFilterScreen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return Directory.systemTemp.createTempSync('groovkin-filter').path;
      }
      return null;
    });
    await GetStorage.init();
  });

  tearDown(Get.reset);

  testWidgets('search filter options scroll on a small screen', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 480);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await _pumpFilter(tester, textScale: 1.6);
    expect(find.text('Search'), findsWidgets);
    expect(tester.takeException(), isNull);

    final end = find.byKey(const Key('search-filter-end'));
    expect(end.hitTestable(), findsNothing);
    final scrollable = (find
            .descendant(
              of: find.byType(SearchFilterScreen),
              matching: find.byType(Scrollable),
            )
            .evaluate()
            .first as StatefulElement)
        .state as ScrollableState;
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    await Scrollable.ensureVisible(end.evaluate().first);
    await tester.pump();
    expect(scrollable.position.pixels, greaterThan(0));
    expect(find.text('300 mi').hitTestable(), findsWidgets);
    expect(find.text('Search'), findsWidgets);

    tester.view.viewInsets = const FakeViewPadding(bottom: 180);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await Scrollable.ensureVisible(end.evaluate().first);
    await tester.pump();
    expect(find.text('300 mi').hitTestable(), findsWidgets);
    expect(find.text('Search'), findsWidgets);
    tester.view.resetViewInsets();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await _pumpFilter(tester, textScale: 1.0);
    expect(find.text('Date'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search filter still scrolls at a larger text scale',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _pumpFilter(tester, textScale: 1.3);
    final end = find.byKey(const Key('search-filter-end'));
    await Scrollable.ensureVisible(end.evaluate().first);
    await tester.pump();
    expect(find.text('300 mi').hitTestable(), findsWidgets);
    expect(find.text('Search'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpFilter(WidgetTester tester, {required double textScale}) {
  return tester.pumpWidget(
    GetMaterialApp(
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const SearchFilterScreen(),
    ),
  );
}
