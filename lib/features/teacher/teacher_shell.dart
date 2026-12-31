import '../../core/i18n/i18n.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/push/push_service.dart';
import '../../core/realtime/stomp_service.dart';
import '../comm/absence_screens.dart';
import '../comm/chat_screens.dart';
import '../comm/comm_repository.dart';
import 'attendance_queue.dart';
import 'content_providers.dart';
import 'events_tab.dart';
import 'menu_access.dart';
import 'notices_tab.dart';
import 'teacher_home_screen.dart';
import 'teacher_dashboard.dart';

/// 교사앱 하단 탭 — 내 반(반 목록·출결) · 알림장 · 행사 · 메시지 · 결석·지각 신청. 탭은 처음 열 때 만든다 (시작할 때 불필요한 조회를 줄이려고).
class TeacherShell extends ConsumerStatefulWidget {
  const TeacherShell({super.key});

  @override
  ConsumerState<TeacherShell> createState() => _TeacherShellState();
}

class _TeacherShellState extends ConsumerState<TeacherShell> {
  int _index = 0;
  final _visited = <int>{0};

  StreamSubscription<Map<String, dynamic>>? _userSub;
  StreamSubscription<PushPayload>? _pushSub;
  late final AppLifecycleListener _lifecycle;
  Timer? _refreshDebounce;
  final _dirtyNotices = <String>{};
  final _dirtyEvents = <String>{};

  @override
  void initState() {
    super.initState();
    // 지난번에 못 보낸 오프라인 큐가 있으면 읽어서 보낸다
    Future.microtask(() => ref.read(attendanceQueueProvider.notifier).start());
    // 내가 쓴 알림장·행사의 변화 (개인 큐) + 앱이 앞에 있을 때 받은 푸시 → 목록·상세 갱신
    _userSub = ref.read(stompServiceProvider).watch('/user/queue/events').listen(_onRealtime);
    _pushSub = ref.read(pushServiceProvider).messages.listen(_onPush);
    // 운영사가 메뉴를 켜고 끈 것을 앱으로 돌아올 때 반영한다 (SAAS-008)
    _lifecycle = AppLifecycleListener(onResume: () => ref.invalidate(institutionMenusProvider));
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _pushSub?.cancel();
    _lifecycle.dispose();
    _refreshDebounce?.cancel();
    super.dispose();
  }

  void _onRealtime(Map<String, dynamic> m) {
    final type = m['type'];
    if (type == 'notice.read' || type == 'notice.sent') {
      _markDirty(notice: m['noticeId'] as String?);
    } else if (type == 'event.responded') {
      _markDirty(event: m['eventId'] as String?);
    } else if (type == 'absence.requested') {
      ref.invalidate(staffAbsenceRequestsProvider);
    }
  }

  void _onPush(PushPayload p) {
    if (p.type == 'notice') _markDirty(notice: p.data['noticeId']);
    if (p.type == 'event') _markDirty(event: p.data['eventId']);
    if (p.type == 'chat') ref.invalidate(conversationsProvider(true));
    if (p.type == 'absence_request') ref.invalidate(staffAbsenceRequestsProvider);
    if (p.type == 'staff_memo' || p.type == 'attendance_missing') ref.invalidate(teacherTodayProvider);
  }

  /// 수신 확인이 몰려올 수 있어 0.8초 모아서 한 번에 다시 읽는다
  void _markDirty({String? notice, String? event}) {
    if (notice != null) _dirtyNotices.add(notice);
    if (event != null) _dirtyEvents.add(event);
    if (notice == null && event == null) return;
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      if (_dirtyNotices.isNotEmpty) {
        final ids = _dirtyNotices.toList();
        _dirtyNotices.clear();
        invalidateNotices(ref);
        for (final id in ids) {
          invalidateNotices(ref, id: id);
        }
      }
      if (_dirtyEvents.isNotEmpty) {
        final ids = _dirtyEvents.toList();
        _dirtyEvents.clear();
        invalidateEvents(ref);
        for (final id in ids) {
          invalidateEvents(ref, id: id);
        }
      }
    });
  }

  static const _tabs = <Widget>[TeacherHomeScreen(), TeacherNoticesTab(), TeacherEventsTab(), ChatListScreen(staff: true), StaffAbsenceScreen()];

  @override
  Widget build(BuildContext context) {
    final shown = visibleTeacherTabs(ref.watch(disabledMenusProvider));
    // 보던 탭의 메뉴가 꺼졌으면 '내 반'으로
    final index = shown.contains(_index) ? _index : 0;
    final destinations = [
      // 디자인: 첫 탭 = '내 반'(담당 반 목록 → 반을 눌러 원터치 출결)
      NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home_rounded), label: ref.t('내 반')),
      NavigationDestination(icon: const Icon(Icons.menu_book_outlined), selectedIcon: const Icon(Icons.menu_book), label: ref.t('알림장')),
      NavigationDestination(icon: const Icon(Icons.event_outlined), selectedIcon: const Icon(Icons.event), label: ref.t('행사')),
      NavigationDestination(icon: const Icon(Icons.chat_bubble_outline), selectedIcon: const Icon(Icons.chat_bubble), label: ref.t('메시지')),
      NavigationDestination(icon: const Icon(Icons.event_busy_outlined), selectedIcon: const Icon(Icons.event_busy), label: ref.t('신청')),
    ];
    return Scaffold(
      body: IndexedStack(
        index: index,
        children: [for (var i = 0; i < _tabs.length; i++) _visited.contains(i) && shown.contains(i) ? _tabs[i] : const SizedBox.shrink()],
      ),
      // NavigationBar 는 탭이 2개 이상이어야 한다
      bottomNavigationBar: shown.length < 2
          ? null
          : NavigationBar(
              selectedIndex: shown.indexOf(index),
              onDestinationSelected: (i) => setState(() {
                _index = shown[i];
                _visited.add(_index);
              }),
              destinations: [for (final i in shown) destinations[i]],
            ),
    );
  }
}

/// 끈 메뉴를 뺀 탭 번호 (0 '내 반'은 늘 보인다)
List<int> visibleTeacherTabs(Set<String> disabledMenus) {
  const menus = [null, TeacherMenu.notices, TeacherMenu.events, TeacherMenu.messages, TeacherMenu.absence];
  return [
    for (final (i, m) in menus.indexed)
      if (!disabledMenus.contains(m)) i,
  ];
}
