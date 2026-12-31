import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttokttok_app/app/flavor.dart';
import 'package:ttokttok_app/core/auth/auth_controller.dart';
import 'package:ttokttok_app/core/providers.dart';
import 'package:ttokttok_app/features/teacher/menu_access.dart';
import 'package:ttokttok_app/features/teacher/teacher_dashboard.dart';
import 'package:ttokttok_app/features/teacher/teacher_shell.dart';

class _LoggedIn extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.loggedIn, institutionId: 'i1');
}

ProviderContainer _container(void Function(RequestOptions, RequestInterceptorHandler) onRequest, [List<Override> overrides = const []]) {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(overrides: [
    appConfigProvider.overrideWithValue(const AppConfig(Flavor.teacher)),
    authControllerProvider.overrideWith(_LoggedIn.new),
    ...overrides,
  ]);
  addTearDown(container.dispose);
  container.read(apiClientProvider).dio.interceptors
    ..clear()
    ..add(InterceptorsWrapper(onRequest: onRequest));
  return container;
}

void _menus(RequestOptions o, RequestInterceptorHandler h, List<String> disabled) =>
    h.resolve(Response<Map<String, dynamic>>(requestOptions: o, statusCode: 200, data: {'disabledMenus': disabled}));

void main() {
  test('끈 메뉴의 탭만 빠지고 내 반은 늘 남는다', () {
    expect(visibleTeacherTabs(const {}), [0, 1, 2, 3, 4]);
    expect(visibleTeacherTabs(const {'/notices', '/messages', '/stats'}), [0, 2, 4]);
    expect(visibleTeacherTabs(const {'/notices', '/events', '/messages', '/absence-requests'}), [0]);
  });

  test('오늘 할 일에서 끈 메뉴의 항목을 빼고 나머지는 남긴다', () {
    final d = TeacherToday(const {
      'notArrived': [<String, dynamic>{}],
      'absenceRequests': [<String, dynamic>{}],
      'notices': [<String, dynamic>{}],
      'events': [<String, dynamic>{}],
      'work': <String, dynamic>{'hasShuttleRoutes': true, 'weekMinutes': 90},
    });
    final f = d.without(const {'/absence-requests', '/notices', '/shuttle'});
    expect(f.attendanceTodo, 1);
    expect(f.commTodo, 1);
    expect(f.work['hasShuttleRoutes'], isFalse);
    expect(f.work['weekMinutes'], 90);
    expect(d.without(const {}).commTodo, 2);
  });

  testWidgets('끈 메뉴 화면은 안내로 바뀌고 켜 둔 메뉴 화면은 그대로 보인다', (tester) async {
    final paths = <String>[];
    final container = _container((o, h) {
      paths.add(o.path);
      _menus(o, h, ['/albums']);
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Column(children: [
          Expanded(child: MenuGate(menu: TeacherMenu.albums, child: Text('앨범 화면'))),
          Expanded(child: MenuGate(menu: TeacherMenu.notices, child: Text('알림장 화면'))),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(paths, ['institution/menus']);
    expect(find.text('앨범 화면'), findsNothing);
    expect(find.text('이 기관에서 사용하지 않는 메뉴입니다'), findsOneWidget);
    expect(find.text('알림장 화면'), findsOneWidget);
  });

  testWidgets('메뉴를 읽지 못하면 막지 않는다', (tester) async {
    final container = _container((o, h) => h.reject(DioException(requestOptions: o, type: DioExceptionType.connectionError)));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: MenuGate(menu: TeacherMenu.albums, child: Text('앨범 화면'))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('앨범 화면'), findsOneWidget);
  });

  testWidgets('교직원 출퇴근을 끄면 오늘 할 일에서 출근 단추를 숨긴다', (tester) async {
    final container = _container(
      (o, h) => o.path == 'institution/menus'
          ? _menus(o, h, ['/staff-attendance'])
          : h.resolve(Response<Map<String, dynamic>>(requestOptions: o, statusCode: 200, data: const {
              'widgets': [
                {'key': 'work-memos', 'visible': true},
                {'key': 'today-classes', 'visible': false},
              ],
            })),
      [teacherTodayProvider.overrideWith((ref) async => TeacherToday(const {}))],
    );
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: TeacherTodayScreen())));
    await tester.pumpAndSettle();
    expect(find.text('아직 출근 전입니다'), findsOneWidget);
    expect(find.text('출근'), findsNothing);
  });
}
