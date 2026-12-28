import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';

// DASH-017 위젯 배치 (앱): '오늘 할 일' 화면의 항목을 켜고 끄고 순서를 바꾼다.
// 계정별로 저장하며 관리자 웹의 교사 대시보드와 같은 배치를 쓴다. API: GET·PUT·DELETE /me/dashboard-layout/TEACHER

/// 위젯 key → 이름. key·기본 순서는 관리자 웹 TEACHER_WIDGETS 와 같아야 한다
const teacherWidgetLabels = <String, String>{
  'today-classes': '오늘 내 수업',
  'attendance-todo': '출결 할 일',
  'cautions': '오늘 원생 주의 정보',
  'comm-todo': '소통 할 일',
  'progress': '진도 기록',
  'work-memos': '내 근무 · 공지',
};

typedef DashWidget = ({String key, bool visible});

/// 저장된 순서를 따르고, 저장에 없는(새로 생긴) 위젯은 끝에 보이게 붙인다. 이 앱이 모르는 위젯은 버리지 않고 맨 뒤에 둔다 —
/// 앱에서 저장해도 웹에만 있는 위젯의 설정이 지워지지 않게.
List<DashWidget> mergeTeacherLayout(List<DashWidget> saved) {
  final known = saved.where((w) => teacherWidgetLabels.containsKey(w.key));
  final keys = {for (final w in saved) w.key};
  return [
    ...known,
    for (final k in teacherWidgetLabels.keys)
      if (!keys.contains(k)) (key: k, visible: true),
    ...saved.where((w) => !teacherWidgetLabels.containsKey(w.key)),
  ];
}

const _path = 'me/dashboard-layout/TEACHER';
Options _options() => Options(extra: {'noInstitution': true});

final teacherLayoutProvider = FutureProvider.autoDispose<List<DashWidget>>((ref) async {
  try {
    final r = await ref.watch(apiClientProvider).dio.get<Map<String, dynamic>>(_path, options: _options());
    return mergeTeacherLayout([
      for (final w in (r.data?['widgets'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>())
        (key: w['key'] as String, visible: w['visible'] as bool),
    ]);
  } catch (e) {
    throw ApiException.from(e);
  }
});

/// 앱바의 '화면 구성' 버튼
class TeacherLayoutButton extends ConsumerWidget {
  const TeacherLayoutButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
        tooltip: tr('화면 구성'),
        icon: const Icon(Icons.tune),
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          try {
            // 저장된 배치를 못 읽은 채로 열면 기본값으로 덮어쓰게 되므로 먼저 읽는다
            if (ref.read(teacherLayoutProvider).hasError) ref.invalidate(teacherLayoutProvider);
            final widgets = await ref.read(teacherLayoutProvider.future);
            if (!context.mounted) return;
            await showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => _LayoutSheet(widgets));
          } catch (e) {
            messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
          }
        },
      );
}

class _LayoutSheet extends ConsumerStatefulWidget {
  const _LayoutSheet(this.initial);
  final List<DashWidget> initial;

  @override
  ConsumerState<_LayoutSheet> createState() => _LayoutSheetState();
}

class _LayoutSheetState extends ConsumerState<_LayoutSheet> {
  late final List<DashWidget> _list = widget.initial.where((w) => teacherWidgetLabels.containsKey(w.key)).toList();
  late final List<DashWidget> _others = widget.initial.where((w) => !teacherWidgetLabels.containsKey(w.key)).toList();
  bool _busy = false;
  String? _error;

  void _move(int i, int d) => setState(() => _list.insert(i + d, _list.removeAt(i)));

  Future<void> _run(Future<void> Function(Dio dio) call) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await call(ref.read(apiClientProvider).dio);
      ref.invalidate(teacherLayoutProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  void _save() => _run((dio) => dio.put<dynamic>(
        _path,
        data: {
          'widgets': [
            for (final w in [..._list, ..._others]) {'key': w.key, 'visible': w.visible},
          ],
        },
        options: _options(),
      ));

  void _reset() => _run((dio) => dio.delete<dynamic>(_path, options: _options()));

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('화면 구성'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(tr('보일 항목과 순서를 정합니다. 이 계정의 관리자 웹 화면에도 똑같이 적용됩니다.'),
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: Column(children: [
                  for (final (i, w) in _list.indexed)
                    CheckboxListTile(
                      key: ValueKey(w.key),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(tr(teacherWidgetLabels[w.key]!)),
                      value: w.visible,
                      onChanged: _busy ? null : (v) => setState(() => _list[i] = (key: w.key, visible: v ?? false)),
                      secondary: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(tooltip: tr('위로'), icon: const Icon(Icons.keyboard_arrow_up), onPressed: _busy || i == 0 ? null : () => _move(i, -1)),
                        IconButton(
                            tooltip: tr('아래로'),
                            icon: const Icon(Icons.keyboard_arrow_down),
                            onPressed: _busy || i == _list.length - 1 ? null : () => _move(i, 1)),
                      ]),
                    ),
                ]),
              ),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: AppColors.error))),
            const SizedBox(height: 12),
            FilledButton(onPressed: _busy ? null : _save, child: Text(tr('저장'))),
            TextButton(onPressed: _busy ? null : _reset, child: Text(tr('기본값으로 되돌리기'))),
          ]),
        ),
      );
}
