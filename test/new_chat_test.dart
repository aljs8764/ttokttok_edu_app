import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttokttok_app/app/flavor.dart';
import 'package:ttokttok_app/core/providers.dart';
import 'package:ttokttok_app/features/comm/comm_models.dart';
import 'package:ttokttok_app/features/teacher/new_chat.dart';

Map<String, dynamic> _conv(String id, String guardian) => {
      'id': id, 'institutionName': '똑똑영어', 'studentId': 's1', 'studentName': '김하나', 'guardian': {'userId': 'u-$id', 'name': guardian}, 'unread': 0,
    };

/// 시트를 띄우고, 닫힐 때 고른 대화를 [picked] 에 담는다
Future<void> _show(
  WidgetTester tester, {
  String? studentId,
  required void Function(RequestOptions, RequestInterceptorHandler) onOpen,
  required List<Conversation?> picked,
  List<String>? keywords,
}) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(const AppConfig(Flavor.teacher))]);
  addTearDown(container.dispose);
  container.read(apiClientProvider).dio.interceptors
    ..clear()
    ..add(InterceptorsWrapper(onRequest: (o, h) {
      switch (o.path) {
        case 'students':
          final keyword = o.queryParameters['keyword'] as String;
          keywords?.add(keyword);
          h.resolve(Response<Map<String, dynamic>>(requestOptions: o, statusCode: 200, data: {
            'items': [
              {'id': 's1', 'name': '김하나', 'classroomIds': ['c1']},
              if (keyword.isEmpty) {'id': 's2', 'name': '이두리', 'classroomIds': <String>[]},
            ],
          }));
        case 'classes':
          h.resolve(Response<List<dynamic>>(requestOptions: o, statusCode: 200, data: <dynamic>[]));
        default:
          onOpen(o, h);
      }
    }));
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked.add(await showModalBottomSheet<Conversation>(context: context, builder: (_) => NewChatSheet(studentId: studentId))),
            child: const Text('열기'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('열기'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('원생을 찾아 고르면 보호자가 한 명일 때 바로 대화를 연다', (tester) async {
    final picked = <Conversation?>[];
    final keywords = <String>[];
    Object? body;
    await _show(tester, picked: picked, keywords: keywords, onOpen: (o, h) {
      expect(o.path, 'conversations/open');
      body = o.data;
      h.resolve(Response<List<dynamic>>(requestOptions: o, statusCode: 200, data: [_conv('v1', '김엄마')]));
    });
    expect(find.text('이두리'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '하나');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(keywords, ['', '하나']);
    expect(find.text('이두리'), findsNothing);

    await tester.tap(find.text('김하나'));
    await tester.pumpAndSettle();
    expect(body, {'studentId': 's1'});
    expect(picked.single?.id, 'v1');
  });

  testWidgets('원생 상세에서 열면 보호자가 여럿일 때 누구에게 보낼지 고른다', (tester) async {
    final picked = <Conversation?>[];
    await _show(tester, studentId: 's1', picked: picked, onOpen: (o, h) {
      h.resolve(Response<List<dynamic>>(requestOptions: o, statusCode: 200, data: [_conv('v1', '김엄마'), _conv('v2', '김아빠')]));
    });
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('김아빠'));
    await tester.pumpAndSettle();
    expect(picked.single?.id, 'v2');
  });

  testWidgets('앱에 연결된 보호자가 없으면 이유를 보여 주고 다른 원생을 고를 수 있다', (tester) async {
    final picked = <Conversation?>[];
    await _show(tester, picked: picked, onOpen: (o, h) {
      h.reject(DioException(
        requestOptions: o,
        response: Response<Map<String, dynamic>>(requestOptions: o, statusCode: 400, data: {'code': 'NO_LINKED_GUARDIAN', 'message': '앱에 연결된 보호자가 없습니다'}),
      ));
    });
    await tester.tap(find.text('김하나'));
    await tester.pumpAndSettle();
    expect(find.text('앱에 연결된 보호자가 없습니다'), findsOneWidget);
    expect(find.text('이두리'), findsOneWidget);
    expect(picked, isEmpty);
  });
}
