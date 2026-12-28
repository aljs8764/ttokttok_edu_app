import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttokttok_app/app/flavor.dart';
import 'package:ttokttok_app/core/providers.dart';
import 'package:ttokttok_app/features/teacher/teacher_dashboard.dart';
import 'package:ttokttok_app/features/teacher/teacher_layout.dart';

void main() {
  test('저장이 없으면 기본 순서로 모두 보인다', () {
    final l = mergeTeacherLayout(const []);
    expect(l.map((w) => w.key), teacherWidgetLabels.keys);
    expect(l.every((w) => w.visible), isTrue);
  });

  test('저장한 순서를 따르고 새 위젯은 보이게 붙이며 모르는 위젯도 남긴다', () {
    final l = mergeTeacherLayout(const [(key: 'web-only', visible: false), (key: 'comm-todo', visible: false), (key: 'cautions', visible: true)]);
    expect(l.map((w) => w.key), ['comm-todo', 'cautions', 'today-classes', 'attendance-todo', 'progress', 'work-memos', 'web-only']);
    expect(l.first.visible, isFalse);
    expect(l.last.visible, isFalse);
  });

  testWidgets('끈 항목은 숨기고, 화면 구성에서 켜면 저장하고 보여 준다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var saved = <dynamic>[
      {'key': 'comm-todo', 'visible': true},
      {'key': 'today-classes', 'visible': false},
    ];
    final container = ProviderContainer(overrides: [
      appConfigProvider.overrideWithValue(const AppConfig(Flavor.teacher)),
      teacherTodayProvider.overrideWith((ref) async => TeacherToday(const {})),
    ]);
    addTearDown(container.dispose);
    container.read(apiClientProvider).dio.interceptors
      ..clear()
      ..add(InterceptorsWrapper(onRequest: (o, h) {
        if (o.method == 'PUT') saved = (o.data as Map<String, dynamic>)['widgets'] as List<dynamic>;
        h.resolve(Response<Map<String, dynamic>>(requestOptions: o, statusCode: 200, data: {'widgets': saved.cast<Map<String, dynamic>>()}));
      }));

    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: TeacherTodayScreen())));
    await tester.pumpAndSettle();
    expect(find.text('소통 할 일'), findsOneWidget);
    expect(find.text('오늘 내 수업'), findsNothing);

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.tap(find.text('오늘 내 수업'));
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(saved.length, teacherWidgetLabels.length);
    expect(saved[1], {'key': 'today-classes', 'visible': true});
    expect(find.text('화면 구성'), findsNothing); // 창이 닫혔다
    expect(find.text('오늘 내 수업'), findsOneWidget);
  });
}
