import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';
import '../comm/comm_models.dart';
import '../comm/comm_repository.dart';
import 'content_models.dart' show StudentRef;
import 'content_repository.dart';
import 'models.dart' show Classroom;
import 'teacher_providers.dart';

// NTC-008 교직원이 먼저 말 걸기. 원생을 고르면 앱에 연결된 보호자마다 대화가 하나씩 열린다(이미 있으면 그 대화).
// 메시지를 보내기 전의 빈 대화는 서버가 양쪽 목록에 넣지 않으므로, 열어 보기만 해도 학부모에게 보이지 않는다.
// 서버가 교사는 담당 반 원생만 허용한다. API: POST /conversations/open

/// [studentId] 가 없으면 원생부터 고른다
Future<void> startNewChat(BuildContext context, WidgetRef ref, {String? studentId}) async {
  final router = GoRouter.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final c = await showModalBottomSheet<Conversation>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => NewChatSheet(studentId: studentId),
  );
  if (c == null) return;
  await router.push('/chat/${c.id}?title=${Uri.encodeComponent('${c.studentName} · ${c.guardianName}')}&staff=true');
  container.invalidate(conversationsProvider(true));
}

/// 고른 대화를 돌려주고 닫힌다. 보호자가 둘 이상이면 누구에게 보낼지 한 번 더 고른다.
class NewChatSheet extends ConsumerStatefulWidget {
  const NewChatSheet({super.key, this.studentId});

  final String? studentId;

  @override
  ConsumerState<NewChatSheet> createState() => _NewChatSheetState();
}

class _NewChatSheetState extends ConsumerState<NewChatSheet> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<StudentRef>? _students;
  List<Conversation>? _guardians;
  bool _opening = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final id = widget.studentId;
    id == null ? _find() : _open(id);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final keyword = _search.text.trim();
    try {
      final r = await ref.read(contentRepositoryProvider).searchStudents(keyword);
      // 그사이 검색어가 바뀌었으면 늦게 온 결과는 버린다
      if (!mounted || _search.text.trim() != keyword) return;
      setState(() {
        _students = r;
        _error = null;
      });
    } catch (e) {
      if (mounted && _search.text.trim() == keyword) setState(() => _error = errorMessage(e));
    }
  }

  void _onQuery(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _find);
  }

  Future<void> _open(String studentId) async {
    if (_opening) return;
    _opening = true;
    _error = null;
    if (_students != null) setState(() {});
    try {
      final list = await ref.read(commRepositoryProvider).openAsStaff(studentId);
      if (!mounted) return;
      if (list.length == 1) {
        Navigator.pop(context, list.first);
        return;
      }
      setState(() => _guardians = list);
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final guardians = _guardians;
    final picking = widget.studentId == null && guardians == null;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 20, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(guardians == null ? tr('새 대화') : tr('누구에게 보낼까요?'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        if (picking)
          TextField(
            controller: _search,
            enabled: !_opening,
            onChanged: _onQuery,
            decoration: InputDecoration(
              labelText: tr('원생 찾기'),
              hintText: tr('이름 또는 보호자 번호 뒷 4자리'),
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: AppColors.error))),
        if (_opening || (picking && _students == null && _error == null))
          const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        Flexible(
          child: ListView(shrinkWrap: true, children: guardians != null ? _guardianTiles(guardians) : (picking ? _studentTiles() : const [])),
        ),
      ]),
    );
  }

  List<Widget> _guardianTiles(List<Conversation> list) => [
        for (final c in list)
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(c.guardianName),
            subtitle: Text(tr('{0} 보호자', [c.studentName])),
            onTap: () => Navigator.pop(context, c),
          ),
      ];

  List<Widget> _studentTiles() {
    final list = _students;
    if (list == null) return const [];
    if (list.isEmpty) {
      return [Padding(padding: const EdgeInsets.all(16), child: Text(tr('찾는 원생이 없습니다'), style: const TextStyle(color: AppColors.textSecondary)))];
    }
    // 이름이 같은 원생을 구별할 수 있게 반 이름을 함께 보여 준다
    final classNames = <String, String>{for (final c in ref.watch(classesProvider).valueOrNull ?? const <Classroom>[]) c.id: c.name};
    return [
      for (final s in list)
        ListTile(
          title: Text(s.name),
          subtitle: switch (s.classroomIds.map((id) => classNames[id]).nonNulls.join(', ')) {
            '' => null,
            final names => Text(names),
          },
          enabled: !_opening,
          onTap: () => _open(s.id),
        ),
    ];
  }
}
