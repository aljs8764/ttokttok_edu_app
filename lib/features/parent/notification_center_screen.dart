import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/push_navigation.dart';
import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';
import '../../core/push/push_service.dart';
import 'models.dart';
import 'notices_tab.dart';
import 'parent_providers.dart';

/// PAR-002 알림 센터 — 앱 푸시로 받은 알림 모아 보기 (서버가 90일 보관).
/// 화면을 열면 보이는 알림까지 읽음 처리하고, 누르면 푸시를 눌렀을 때와 같은 화면으로 간다.
class NotificationCenterScreen extends ConsumerWidget {
  const NotificationCenterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('알림'))),
      body: RefreshIndicator(
        onRefresh: () => ref.read(notificationsProvider.notifier).refresh(),
        child: list.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [const SizedBox(height: 100), Center(child: Text(errorMessage(e)))]),
          data: (s) {
            if (s.items.isEmpty) {
              return ListView(children: [
                const SizedBox(height: 100),
                const Icon(Icons.notifications_none_rounded, size: 48, color: AppColors.muted),
                const SizedBox(height: 12),
                Center(child: Text(tr('받은 알림이 없습니다'), style: const TextStyle(color: AppColors.textSecondary))),
              ]);
            }
            return NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.extentAfter < 300) unawaited(ref.read(notificationsProvider.notifier).loadMore());
                return false;
              },
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                itemCount: s.items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) => _Tile(s.items[i], onTap: () => openFromPush(ref, PushPayload(s.items[i].data))),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.n, {required this.onTap});

  final ParentNotification n;
  final VoidCallback onTap;

  static IconData _icon(String type) => switch (type) {
        'attendance' => Icons.login_rounded,
        'attendance_missing' => Icons.warning_amber_rounded,
        'notice' => Icons.mail_outline,
        'event' => Icons.flag_outlined,
        'chat' => Icons.chat_bubble_outline,
        'survey' => Icons.assignment_outlined,
        'album' => Icons.photo_library_outlined,
        'absence_request' => Icons.event_busy_outlined,
        'invoice' => Icons.receipt_long_outlined,
        'shuttle' => Icons.directions_bus_outlined,
        'consult' => Icons.event_available_outlined,
        'community' => Icons.forum_outlined,
        _ => Icons.notifications_none_rounded,
      };

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          onTap: onTap,
          leading: Icon(_icon(n.type), color: AppColors.ink),
          title: Text(n.title, style: TextStyle(fontSize: 15, fontWeight: n.read ? FontWeight.w500 : FontWeight.w800)),
          subtitle: Text(
            '${n.body}\n${relativeTime(n.createdAt)}',
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(height: 1.4, color: AppColors.textSecondary),
          ),
          trailing: n.read ? null : const Icon(Icons.circle, size: 8, color: AppColors.highlight),
        ),
      );
}
