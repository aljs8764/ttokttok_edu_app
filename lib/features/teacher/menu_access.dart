import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';

// SAAS-008 메뉴 그룹에서 끈 메뉴. 서버가 그 메뉴의 API 를 403 MENU_DISABLED 로 막으므로 교사앱도 들어가는 곳을 숨긴다.
// 대시보드(/dashboard)를 꺼도 '오늘 할 일'은 남긴다 (서버도 /dashboard/teacher 는 막지 않는다).
// 키는 관리자 웹 경로 — 백엔드 MenuAccessInterceptor 의 표와 같아야 한다. API: GET /institution/menus

abstract final class TeacherMenu {
  static const notices = '/notices';
  static const events = '/events';
  static const messages = '/messages';
  static const absence = '/absence-requests';
  static const albums = '/albums';
  static const consults = '/consults';
  static const shuttle = '/shuttle';
  static const staffAttendance = '/staff-attendance';
  static const community = '/community';
}

/// 기관별로 따로 둔다 — 기관을 바꿨을 때 앞 기관의 값이 잠깐 쓰이지 않게
final institutionMenusProvider = FutureProvider.family<Set<String>, String>((ref, institutionId) async {
  try {
    final r = await ref.watch(apiClientProvider).dio.get<Map<String, dynamic>>('institution/menus');
    return {...(r.data?['disabledMenus'] as List<dynamic>? ?? const []).cast<String>()};
  } catch (e) {
    throw ApiException.from(e);
  }
});

/// 지금 기관에서 끈 메뉴. 아직 못 읽었으면 모두 켜진 것으로 본다 (웹과 같음, 실제 차단은 서버가 한다)
final disabledMenusProvider = Provider<Set<String>>((ref) {
  final id = ref.watch(authControllerProvider.select((s) => s.institutionId));
  if (id == null) return const {};
  return ref.watch(institutionMenusProvider(id)).valueOrNull ?? const {};
});

/// 끈 메뉴의 화면으로 들어오면(알림을 눌렀거나 보는 중에 꺼진 경우) 화면 대신 안내를 보여 준다
class MenuGate extends ConsumerWidget {
  const MenuGate({super.key, required this.menu, required this.child});

  final String menu;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(disabledMenusProvider).contains(menu)) return child;
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(tr('이 기관에서 사용하지 않는 메뉴입니다'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary)),
        ),
      ),
    );
  }
}
