import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttokttok_app/app/flavor.dart';
import 'package:ttokttok_app/core/api/api_error.dart';
import 'package:ttokttok_app/core/providers.dart';
import 'package:ttokttok_app/features/comm/album_screens.dart';
import 'package:ttokttok_app/features/teacher/content_models.dart';
import 'package:ttokttok_app/features/teacher/content_repository.dart';

ProviderContainer _container(void Function(RequestOptions, RequestInterceptorHandler) onRequest) {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(const AppConfig(Flavor.teacher))]);
  addTearDown(container.dispose);
  container.read(apiClientProvider).dio.interceptors
    ..clear()
    ..add(InterceptorsWrapper(onRequest: onRequest));
  return container;
}

const _album = <String, dynamic>{
  'id': 'a1', 'title': '봄 소풍', 'author': {'name': '김교사'}, 'createdAt': '2026-12-30T03:00:00Z', 'itemCount': 2, 'items': <dynamic>[], 'recipients': 7,
};

void main() {
  test('서버가 받는 형식만 앨범에 올린다', () {
    expect(ContentRepository.albumMime('IMG_1.JPG'), 'image/jpeg');
    expect(ContentRepository.albumMime('clip.mov'), 'video/quicktime');
    expect(ContentRepository.albumMime('clip.3gp'), isNull);
  });

  test('응답을 못 받으면 다시 눌러도 같은 키로 보내고, 성공한 뒤에는 새 키를 쓴다', () async {
    final keys = <Object?>[];
    final container = _container((o, h) {
      keys.add(o.headers['Idempotency-Key']);
      if (keys.length <= 3) {
        h.reject(DioException(requestOptions: o, type: DioExceptionType.connectionError));
      } else {
        h.resolve(Response<Map<String, dynamic>>(requestOptions: o, statusCode: 201, data: _album));
      }
    });
    final repo = container.read(contentRepositoryProvider);
    Future<void> send() => repo.createAlbum(title: '봄 소풍', fileIds: const ['f1'], targets: const [Target(scope: 'CLASS', id: 'c1')]);

    await expectLater(send(), throwsA(isA<ApiException>()));
    await send();
    await send();

    expect(keys.length, 5);
    expect(keys.first, isNotNull);
    expect(keys.take(4).toSet().length, 1);
    expect(keys.last, isNot(keys.first));
  });

  testWidgets('교사앱 상세에서 확인하고 지우면 이전 화면으로 돌아간다', (tester) async {
    await initializeDateFormatting('ko_KR');
    final deleted = <String>[];
    final container = _container((o, h) {
      if (o.method == 'DELETE') {
        deleted.add(o.path);
        h.resolve(Response<dynamic>(requestOptions: o, statusCode: 204));
      } else {
        h.resolve(Response<Map<String, dynamic>>(requestOptions: o, statusCode: 200, data: _album));
      }
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AlbumDetailScreen(id: 'a1', staff: true))),
            child: const Text('열기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('원생 7명에게 공개'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(deleted, ['albums/a1']);
    expect(find.text('열기'), findsOneWidget);
  });
}
