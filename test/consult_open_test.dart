import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttokttok_app/app/flavor.dart';
import 'package:ttokttok_app/core/providers.dart';
import 'package:ttokttok_app/features/comm/consult_open_sheet.dart';

Future<void> _show(WidgetTester tester, void Function(RequestOptions, RequestInterceptorHandler) onPost, List<(int, int)?> result) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(const AppConfig(Flavor.teacher))]);
  addTearDown(container.dispose);
  container.read(apiClientProvider).dio.interceptors
    ..clear()
    ..add(InterceptorsWrapper(onRequest: onPost));
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result.add(await showModalBottomSheet<(int, int)>(
              context: context,
              isScrollControlled: true,
              builder: (_) => ConsultOpenSheet(initialStart: DateTime(2030, 3, 4, 16)),
            )),
            child: const Text('시트'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('시트'));
  await tester.pumpAndSettle();
}

void main() {
  // 앱은 bootstrap 에서 한다
  setUpAll(() => initializeDateFormatting('ko'));

  test('상담 시간은 길이와 쉬는 시간만큼 띄워 만든다', () {
    final t = consultTimes(DateTime(2030, 3, 4, 16), minutes: 20, count: 2, breakMinutes: 10);
    expect(t, [
      (DateTime(2030, 3, 4, 16), DateTime(2030, 3, 4, 16, 20)),
      (DateTime(2030, 3, 4, 16, 30), DateTime(2030, 3, 4, 16, 50)),
    ]);
  });

  testWidgets('고른 내용으로 열고, 겹쳐서 빠진 개수를 돌려준다', (tester) async {
    final result = <(int, int)?>[];
    Object? body;
    await _show(tester, (o, h) {
      expect(o.path, 'consult-slots');
      body = o.data;
      h.resolve(Response<List<dynamic>>(requestOptions: o, statusCode: 201, data: <dynamic>[1, 2, 3]));
    }, result);
    expect(find.textContaining('16:00~16:20, 16:30~16:50'), findsOneWidget);

    await tester.tap(find.text('전화'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('4개 열기'));
    await tester.tap(find.text('4개 열기'));
    await tester.pumpAndSettle();
    expect(body, {'date': '2030-03-04', 'startTime': '16:00', 'minutes': 20, 'count': 4, 'breakMinutes': 10, 'mode': 'PHONE', 'location': null});
    expect(result, [(3, 1)]);
  });

  testWidgets('서버가 거절하면 이유를 보여 주고 시트를 닫지 않는다', (tester) async {
    final result = <(int, int)?>[];
    await _show(tester, (o, h) {
      h.reject(DioException(
        requestOptions: o,
        type: DioExceptionType.badResponse,
        response: Response<Map<String, dynamic>>(requestOptions: o, statusCode: 409, data: {'code': 'ALREADY_OPEN', 'message': '이미 열어 둔 상담 시간과 겹칩니다'}),
      ));
    }, result);
    await tester.ensureVisible(find.text('4개 열기'));
    await tester.tap(find.text('4개 열기'));
    await tester.pumpAndSettle();
    expect(find.text('이미 열어 둔 상담 시간과 겹칩니다'), findsOneWidget);
    expect(result, isEmpty);
  });
}
