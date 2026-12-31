import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/auth_controller.dart';
import '../core/providers.dart';
import '../features/auth/change_password_screen.dart';
import '../features/auth/forgot_password_screen.dart';
import '../features/auth/institution_select_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/parent_signup_screen.dart';
import '../features/auth/social_screens.dart';
import '../features/comm/absence_screens.dart';
import '../features/comm/album_screens.dart';
import '../features/comm/billing_screens.dart';
import '../features/comm/chat_screens.dart';
import '../features/comm/community_screens.dart';
import '../features/comm/consult_screens.dart';
import '../features/comm/survey_screens.dart';
import '../features/parent/notice_detail_screen.dart';
import '../features/parent/notification_center_screen.dart';
import '../features/shuttle/shuttle_screens.dart';
import '../features/parent/parent_home_screen.dart';
import '../features/student/link_screen.dart';
import '../features/student/scan_screen.dart';
import '../features/student/student_api.dart';
import '../features/student/student_home_screen.dart';
import '../features/teacher/album_form_screen.dart';
import '../features/teacher/class_attendance_screen.dart';
import '../features/teacher/event_detail_screen.dart';
import '../features/teacher/event_form_screen.dart';
import '../features/teacher/student_detail_screen.dart';
import '../features/teacher/menu_access.dart';
import '../features/teacher/notice_detail_screen.dart';
import '../features/teacher/notice_form_screen.dart';
import '../features/teacher/ops_screens.dart';
import '../features/teacher/progress_screen.dart';
import '../features/teacher/teacher_dashboard.dart';
import '../features/teacher/teacher_shell.dart';
import 'flavor.dart';
import '../core/i18n/i18n.dart';

/// 인증 상태가 바뀌면 go_router 가 redirect 를 다시 돌게 하는 다리
class _AuthListenable extends ChangeNotifier {
  _AuthListenable(Ref<Object?> ref) {
    ref.listen(authControllerProvider, (_, __) => notifyListeners());
  }
}

/// 학생앱: 기기 연결 상태가 바뀌면 redirect 를 다시 돈다
class _StudentListenable extends ChangeNotifier {
  _StudentListenable(Ref<Object?> ref) {
    ref.listen(studentLinkedProvider, (_, __) => notifyListeners());
  }
}

/// 학생앱 (스펙 7-7) — 로그인 없이 연결 코드 → 홈 → QR 스캔
GoRouter _studentRouter(Ref<Object?> ref) => GoRouter(
      initialLocation: '/',
      refreshListenable: _StudentListenable(ref),
      redirect: (context, state) {
        final linked = ref.read(studentLinkedProvider);
        final loc = state.matchedLocation;
        if (!linked) return loc == '/link' ? null : '/link';
        if (loc == '/link') return '/';
        return null;
      },
      routes: [
        GoRoute(path: '/link', builder: (_, __) => const StudentLinkScreen()),
        GoRoute(path: '/', builder: (_, __) => const StudentHomeScreen()),
        GoRoute(path: '/scan', builder: (_, __) => const ScanScreen()),
      ],
    );

/// P3-⑦ 익명 커뮤니티 (교사앱·학부모앱 공통, 학생앱 제외)
final communityRoutes = <RouteBase>[
  GoRoute(path: '/community', builder: (_, __) => const CommunityScreen()),
  GoRoute(path: '/community/me', builder: (_, s) => CommunityMyScreen(showReports: s.uri.queryParameters['tab'] == 'reports')),
  GoRoute(path: '/community/posts/:id', builder: (_, s) => CommunityPostScreen(id: s.pathParameters['id']!)),
];

final routerProvider = Provider<GoRouter>((ref) {
  final flavor = ref.watch(appConfigProvider).flavor;
  if (flavor == Flavor.student) return _studentRouter(ref);
  final teacher = flavor == Flavor.teacher;

  return GoRouter(
    initialLocation: '/',
    refreshListenable: _AuthListenable(ref),
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final loc = state.matchedLocation;

      if (!auth.loggedIn) return (loc == '/login' || loc == (teacher ? '/forgot-password' : '/signup')) ? null : '/login';
      // 임시 비밀번호로 들어온 계정은 비밀번호부터 바꾼다 (AUTH-004)
      if (auth.user!.mustChangePassword) return loc == '/password' ? null : '/password';
      if (teacher && auth.membership == null) return loc == '/institution' ? null : '/institution';
      if (loc == '/login' || loc == '/signup' || loc == '/forgot-password' || loc == '/password' || (loc == '/institution' && auth.user!.staffMemberships.length <= 1)) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/password', builder: (_, __) => const ChangePasswordScreen(forced: true)),
      GoRoute(path: '/institution', builder: (_, __) => const InstitutionSelectScreen()),
      if (teacher) ...[
        GoRoute(path: '/forgot-password', builder: (_, s) => ForgotPasswordScreen(email: s.uri.queryParameters['email'] ?? '')),
        GoRoute(path: '/', builder: (_, __) => const TeacherShell()),
        GoRoute(
          path: '/class/:id',
          builder: (_, s) => ClassAttendanceScreen(classId: s.pathParameters['id']!, className: s.uri.queryParameters['name'] ?? tr('출결')),
        ),
        GoRoute(
          path: '/class/:id/progress',
          builder: (_, s) => ClassProgressScreen(
            classId: s.pathParameters['id']!,
            className: s.uri.queryParameters['name'] ?? '',
            compose: s.uri.queryParameters['new'] == '1',
          ),
        ),
        GoRoute(path: '/students/:id', builder: (_, s) => StudentDetailScreen(id: s.pathParameters['id']!, name: s.uri.queryParameters['name'])),
        // 앨범 (NTC-011) — /albums/new 가 먼저
        GoRoute(path: '/albums', builder: (_, __) => const MenuGate(menu: TeacherMenu.albums, child: AlbumListScreen(staff: true))),
        GoRoute(path: '/albums/new', builder: (_, __) => const MenuGate(menu: TeacherMenu.albums, child: AlbumFormScreen())),
        GoRoute(path: '/albums/:id', builder: (_, s) => MenuGate(menu: TeacherMenu.albums, child: AlbumDetailScreen(id: s.pathParameters['id']!, staff: true))),
        // 알림장 (NTC) — /notices/new 가 /notices/:id 보다 먼저 매칭돼야 한다
        GoRoute(path: '/notices/new', builder: (_, __) => const MenuGate(menu: TeacherMenu.notices, child: NoticeFormScreen())),
        GoRoute(path: '/notices/:id', builder: (_, s) => MenuGate(menu: TeacherMenu.notices, child: TeacherNoticeDetailScreen(id: s.pathParameters['id']!))),
        GoRoute(path: '/notices/:id/edit', builder: (_, s) => MenuGate(menu: TeacherMenu.notices, child: NoticeFormScreen(id: s.pathParameters['id']))),
        // 행사 (EVT)
        GoRoute(path: '/events/new', builder: (_, __) => const MenuGate(menu: TeacherMenu.events, child: EventFormScreen())),
        GoRoute(path: '/events/:id', builder: (_, s) => MenuGate(menu: TeacherMenu.events, child: TeacherEventDetailScreen(id: s.pathParameters['id']!))),
        GoRoute(path: '/events/:id/edit', builder: (_, s) => MenuGate(menu: TeacherMenu.events, child: EventFormScreen(id: s.pathParameters['id']))),
        // 소통 (NTC-007·008, ATT-007)
        GoRoute(
          path: '/chat/:id',
          builder: (_, s) => MenuGate(
            menu: TeacherMenu.messages,
            child: ChatThreadScreen(
              id: s.pathParameters['id']!,
              title: s.uri.queryParameters['title'] ?? tr('메시지'),
              staff: s.uri.queryParameters['staff'] == 'true',
            ),
          ),
        ),
        GoRoute(path: '/today', builder: (_, __) => const MenuGate(menu: TeacherMenu.dashboard, child: TeacherTodayScreen())),
        GoRoute(path: '/absence', builder: (_, __) => const MenuGate(menu: TeacherMenu.absence, child: StaffAbsenceScreen())),
        GoRoute(path: '/staff-attendance', builder: (_, __) => const MenuGate(menu: TeacherMenu.staffAttendance, child: StaffCheckInScreen())),
        GoRoute(path: '/shuttle-drive', builder: (_, __) => const MenuGate(menu: TeacherMenu.shuttle, child: ShuttleDriveScreen())),
        GoRoute(path: '/consults', builder: (_, __) => const MenuGate(menu: TeacherMenu.consults, child: TeacherConsultScreen())),
        ...communityRoutes,
        GoRoute(path: '/settings/social', builder: (_, __) => const SocialLinkScreen()),
        GoRoute(path: '/settings/password', builder: (_, __) => const ChangePasswordScreen(forced: false)),
      ] else ...[
        GoRoute(path: '/', builder: (_, __) => const ParentHomeScreen()),
        GoRoute(path: '/notifications', builder: (_, __) => const NotificationCenterScreen()),
        GoRoute(path: '/signup', builder: (_, __) => const ParentSignupScreen()),
        GoRoute(path: '/notices/:id', builder: (_, s) => NoticeDetailScreen(id: s.pathParameters['id']!)),
        // 소통 (NTC-007·008·010·011, ATT-007)
        GoRoute(path: '/chat', builder: (_, __) => const ChatListScreen(staff: false)),
        GoRoute(
          path: '/chat/:id',
          builder: (_, s) => ChatThreadScreen(
            id: s.pathParameters['id']!,
            title: s.uri.queryParameters['title'] ?? tr('메시지'),
            staff: s.uri.queryParameters['staff'] == 'true',
          ),
        ),
        GoRoute(path: '/absence', builder: (_, __) => const ParentAbsenceScreen()),
        GoRoute(path: '/surveys', builder: (_, __) => const SurveyListScreen()),
        GoRoute(path: '/albums', builder: (_, __) => const AlbumListScreen()),
        GoRoute(path: '/invoices', builder: (_, __) => const InvoiceListScreen()),
        GoRoute(path: '/shuttle', builder: (_, __) => const MyShuttleScreen()),
        GoRoute(path: '/consults', builder: (_, __) => const ParentConsultScreen()),
        ...communityRoutes,
        GoRoute(path: '/counsel-notes', builder: (_, __) => const CounselNotesScreen()),
        GoRoute(path: '/timetable', builder: (_, __) => const TimetableScreen()),
        GoRoute(path: '/settings/social', builder: (_, __) => const SocialLinkScreen()),
        GoRoute(path: '/albums/:id', builder: (_, s) => AlbumDetailScreen(id: s.pathParameters['id']!)),
        GoRoute(path: '/settings/password', builder: (_, __) => const ChangePasswordScreen(forced: false)),
      ],
    ],
  );
});
