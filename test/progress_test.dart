import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttokttok_app/app/flavor.dart';
import 'package:ttokttok_app/core/providers.dart';
import 'package:ttokttok_app/features/teacher/progress_screen.dart';

void main() {
  test('보관된 교재로 쓴 진도를 고칠 때도 그 교재가 목록에 남는다', () {
    const old = (id: 'b0', name: '지난 교재');
    const now = (id: 'b1', name: '수학 3-1');
    expect(textbookOptions(const [now], old), const [old, now]);
    expect(textbookOptions(const [now], now), const [now]);
    expect(textbookOptions(const [now], null), const [now]);
  });

  testWidgets('미기록에서 오면 바로 쓰기 창이 열리고, 저장하면 목록에 보인다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('ko_KR');
    final saved = <Map<String, dynamic>>[];
    final container = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(const AppConfig(Flavor.teacher))]);
    addTearDown(container.dispose);
    container.read(apiClientProvider).dio.interceptors
      ..clear()
      ..add(InterceptorsWrapper(onRequest: (o, h) {
        if (o.method == 'POST') {
          final row = <String, dynamic>{'id': 'p1', 'textbookName': '수학 3-1', 'authorName': '김교사', ...(o.data as Map<String, dynamic>)};
          saved.add(row);
          h.resolve(Response<Map<String, dynamic>>(requestOptions: o, statusCode: 201, data: row));
        } else {
          final data = o.path.endsWith('textbooks') ? <dynamic>[<String, dynamic>{'id': 'b1', 'name': '수학 3-1'}] : <dynamic>[...saved];
          h.resolve(Response<List<dynamic>>(requestOptions: o, statusCode: 200, data: data));
        }
      }));

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ClassProgressScreen(classId: 'c1', className: '햇님반', compose: true)),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('(선택 안 함)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('수학 3-1').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '진도'), '3단원 분수');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(saved.single['content'], '3단원 분수');
    expect(saved.single['textbookId'], 'b1');
    expect(saved.single['homework'], isNull);
    expect(find.text('저장'), findsNothing); // 창이 닫혔다
    expect(find.text('3단원 분수'), findsOneWidget);
  });
}
