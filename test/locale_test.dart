import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttokttok_app/app/flavor.dart';
import 'package:ttokttok_app/core/i18n/i18n.dart';
import 'package:ttokttok_app/core/providers.dart';

/// 실제 통신 없이 me/locale 요청을 받아 적고 [account] 로 답한다
ProviderContainer _container(String account, List<String> calls) {
  final c = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(const AppConfig(Flavor.teacher))]);
  final dio = c.read(apiClientProvider).dio;
  dio.interceptors
    ..clear()
    ..add(InterceptorsWrapper(onRequest: (o, h) {
      calls.add('${o.method} ${o.path} ${o.data ?? ''}'.trim());
      h.resolve(Response<Map<String, dynamic>>(requestOptions: o, statusCode: 200, data: {'locale': account}));
    }));
  addTearDown(c.dispose);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('이 기기에서 고른 언어가 없으면 계정 언어를 쓴다', () async {
    SharedPreferences.setMockInitialValues({});
    final calls = <String>[];
    final c = _container('en', calls);
    await c.read(localeProvider.notifier).syncAccount();
    expect(c.read(localeProvider), 'en');
    expect(calls, ['GET me/locale']);
  });

  test('이 기기에서 고른 언어가 있으면 계정에 저장한다', () async {
    SharedPreferences.setMockInitialValues({'ui_locale': 'ko'});
    final calls = <String>[];
    final c = _container('en', calls);
    await c.read(localeProvider.notifier).syncAccount();
    expect(c.read(localeProvider), 'ko');
    expect(calls, ['PUT me/locale {locale: ko}']);
  });
}
