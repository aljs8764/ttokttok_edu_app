import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import 'menu_access.dart';
import 'new_chat.dart';
import 'ops_screens.dart' show healthAlertsProvider;

// STU-008~010 교사앱 원생 상세: 기본 정보·보호자, 건강·알레르기(보기·고치기), 상담일지(쓰기·고치기·지우기).
// 서버가 교사는 담당 반 원생만 허용한다. 보호자 번호는 원장·실장에게만 전체가 내려온다(교사는 가운데가 가려짐).

class StudentGuardian {
  const StudentGuardian({required this.phone, this.relation, required this.isPrimary, required this.linked});
  final String phone;
  final String? relation;
  final bool isPrimary;

  /// 학부모앱 계정과 연결됨
  final bool linked;

  /// 가려진 번호로는 전화를 걸 수 없다
  bool get callable => phone.isNotEmpty && !phone.contains('*');

  factory StudentGuardian.fromJson(Map<String, dynamic> j) => StudentGuardian(
        phone: j['phone'] as String? ?? '',
        relation: j['relation'] as String?,
        isPrimary: j['isPrimary'] as bool? ?? false,
        linked: j['linkStatus'] == 'LINKED',
      );
}

class StudentDetail {
  const StudentDetail({
    required this.name,
    required this.status,
    this.birthDate,
    this.grade,
    this.memo,
    required this.classNames,
    required this.guardians,
    required this.siblings,
  });

  final String name;
  final String status;
  final DateTime? birthDate;
  final String? grade;
  final String? memo;

  /// 지금 다니는 반 (반 이력 가운데 끝나지 않은 것)
  final List<String> classNames;
  final List<StudentGuardian> guardians;
  final List<String> siblings;

  factory StudentDetail.fromJson(Map<String, dynamic> j) {
    final s = j['student'] as Map<String, dynamic>;
    List<Map<String, dynamic>> maps(Object? v) => (v as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    return StudentDetail(
      name: s['name'] as String,
      status: s['status'] as String,
      birthDate: s['birthDate'] == null ? null : DateTime.parse(s['birthDate'] as String),
      grade: s['grade'] as String?,
      memo: j['memo'] as String?,
      classNames: [for (final c in maps(j['classHistory'])) if (c['toDate'] == null) c['classroomName'] as String],
      guardians: maps(s['guardians']).map(StudentGuardian.fromJson).toList(),
      siblings: [for (final b in maps(j['siblings'])) b['name'] as String],
    );
  }
}

class StudentHealth {
  const StudentHealth({this.allergies, this.conditions, this.notes});
  final String? allergies, conditions, notes;

  bool get isEmpty => allergies == null && conditions == null && notes == null;

  factory StudentHealth.fromJson(Map<String, dynamic> j) =>
      StudentHealth(allergies: j['allergies'] as String?, conditions: j['conditions'] as String?, notes: j['notes'] as String?);
}

class CounselNote {
  const CounselNote({required this.id, required this.authorId, required this.authorName, required this.occurredOn, required this.body, required this.parentVisible});
  final String id, authorId, authorName, body;
  final DateTime occurredOn;
  final bool parentVisible;

  factory CounselNote.fromJson(Map<String, dynamic> j) {
    final author = j['author'] as Map<String, dynamic>;
    return CounselNote(
      id: j['id'] as String,
      authorId: author['id'] as String,
      authorName: author['name'] as String? ?? '',
      occurredOn: DateTime.parse(j['occurredOn'] as String),
      body: j['body'] as String,
      parentVisible: j['parentVisible'] as bool? ?? false,
    );
  }
}

final studentDetailProvider = FutureProvider.autoDispose.family<StudentDetail, String>((ref, id) async {
  final r = await ref.watch(apiClientProvider).dio.get<Map<String, dynamic>>('students/$id');
  return StudentDetail.fromJson(r.data!);
});

final studentHealthProvider = FutureProvider.autoDispose.family<StudentHealth, String>((ref, id) async {
  final r = await ref.watch(apiClientProvider).dio.get<Map<String, dynamic>>('students/$id/health');
  return StudentHealth.fromJson(r.data!);
});

final studentCounselNotesProvider = FutureProvider.autoDispose.family<List<CounselNote>, String>((ref, id) async {
  final r = await ref.watch(apiClientProvider).dio.get<List<dynamic>>('students/$id/counsel-notes');
  return r.data!.map((e) => CounselNote.fromJson(e as Map<String, dynamic>)).toList();
});

const _secondary = TextStyle(fontSize: 13, color: AppColors.textSecondary);

class StudentDetailScreen extends ConsumerWidget {
  const StudentDetailScreen({super.key, required this.id, this.name});
  final String id;

  /// 불러오기 전에 제목으로 보여 줄 이름
  final String? name;

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(studentHealthProvider(id));
    ref.invalidate(studentCounselNotesProvider(id));
    ref.invalidate(studentDetailProvider(id));
    try {
      await ref.read(studentDetailProvider(id).future);
    } catch (_) {
      // 오류는 화면에 표시된다
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(studentDetailProvider(id));
    return Scaffold(
      appBar: AppBar(title: Text(detail.valueOrNull?.name ?? name ?? tr('원생 정보'))),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(errorMessage(e), style: const TextStyle(color: AppColors.textSecondary)),
            TextButton(onPressed: () => ref.invalidate(studentDetailProvider(id)), child: Text(tr('다시 시도'))),
          ]),
        ),
        data: (s) => RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            _BasicCard(s, id: id),
            const SizedBox(height: 12),
            _HealthCard(id),
            const SizedBox(height: 12),
            _CounselCard(id),
          ]),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, this.action, required this.children});
  final String title;
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.card)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(children: [
              Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              if (action != null) action!,
            ]),
          ),
          ...children,
        ]),
      );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.danger = false});
  final String label, value;
  final bool danger;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 92, child: Text(label, style: _secondary)),
          Expanded(
            child: Text(value, style: TextStyle(fontSize: 14, height: 1.4, color: danger ? AppColors.error : null, fontWeight: danger ? FontWeight.w700 : null)),
          ),
        ]),
      );
}

class _BasicCard extends ConsumerWidget {
  const _BasicCard(this.s, {required this.id});
  final StudentDetail s;
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Section(title: tr('기본 정보'), children: [
        if (s.status != 'ACTIVE') _Line(tr('재원 상태'), s.status == 'PAUSED' ? tr('휴원') : tr('퇴원')),
        _Line(tr('다니는 반'), s.classNames.isEmpty ? '-' : s.classNames.join(', ')),
        if (s.birthDate != null) _Line(tr('생년월일'), DateFormat('yyyy.MM.dd').format(s.birthDate!)),
        if (s.grade != null && s.grade!.isNotEmpty) _Line(tr('학년'), s.grade!),
        if (s.siblings.isNotEmpty) _Line(tr('형제·자매'), s.siblings.join(', ')),
        if (s.memo != null && s.memo!.isNotEmpty) _Line(tr('메모'), s.memo!),
        const Divider(height: 24),
        if (s.guardians.isEmpty) Text(tr('등록된 보호자가 없습니다.'), style: _secondary),
        for (final g in s.guardians)
          Row(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    [g.relation ?? tr('보호자'), if (g.isPrimary) tr('대표')].join(' · '),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text('${g.phone} · ${g.linked ? tr('앱 연결됨') : tr('앱 미연결')}', style: _secondary),
                ]),
              ),
            ),
            if (g.callable)
              IconButton(
                icon: const Icon(Icons.call_outlined),
                tooltip: tr('전화 걸기'),
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: g.phone.replaceAll('-', ''))),
              ),
          ]),
        // 앱에 연결된 보호자가 있어야 대화를 열 수 있다 (NTC-008)
        if (s.guardians.any((g) => g.linked) && !ref.watch(disabledMenusProvider).contains(TeacherMenu.messages))
          OutlinedButton.icon(
            onPressed: () => startNewChat(context, ref, studentId: id),
            icon: const Icon(Icons.chat_bubble_outline, size: 18),
            label: Text(tr('보호자에게 메시지')),
          ),
      ]);
}

class _HealthCard extends ConsumerWidget {
  const _HealthCard(this.id);
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final health = ref.watch(studentHealthProvider(id));
    final h = health.valueOrNull;
    return _Section(
      title: tr('건강·알레르기'),
      // 불러오지 못한 채로 고치면 적혀 있던 내용을 빈 값으로 덮어쓰므로, 읽은 뒤에만 연다
      action: h == null || health.hasError
          ? null
          : TextButton(
              onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _HealthSheet(id: id, initial: h)),
              child: Text(tr('고치기')),
            ),
      children: health.when(
        loading: () => const [LinearProgressIndicator()],
        error: (e, _) => [Text(errorMessage(e), style: _secondary)],
        data: (h) => [
          if (h.isEmpty) Text(tr('적힌 내용이 없습니다.'), style: _secondary),
          if (h.allergies != null) _Line(tr('알레르기'), h.allergies!, danger: true),
          if (h.conditions != null) _Line(tr('지병·복용 약'), h.conditions!),
          if (h.notes != null) _Line(tr('참고 사항'), h.notes!),
        ],
      ),
    );
  }
}

class _CounselCard extends ConsumerWidget {
  const _CounselCard(this.id);
  final String id;

  void _open(BuildContext context, [CounselNote? note]) =>
      showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _CounselSheet(studentId: id, note: note));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notes = ref.watch(studentCounselNotesProvider(id));
    final auth = ref.watch(authControllerProvider);
    final manager = auth.membership?.role.isManager ?? false;
    final day = DateFormat('yyyy.MM.dd');
    return _Section(
      title: tr('상담일지'),
      action: TextButton(onPressed: () => _open(context), child: Text(tr('상담일지 쓰기'))),
      children: notes.when(
        loading: () => const [LinearProgressIndicator()],
        error: (e, _) => [Text(errorMessage(e), style: _secondary)],
        data: (list) => [
          if (list.isEmpty) Text(tr('아직 상담일지가 없습니다.'), style: _secondary),
          for (final n in list) ...[
            const Divider(height: 20),
            Row(children: [
              Expanded(
                child: Text(
                  [day.format(n.occurredOn), n.authorName, if (n.parentVisible) tr('학부모 공개')].join(' · '),
                  style: _secondary,
                ),
              ),
              // 고치기·지우기는 쓴 사람과 원장·실장만 (서버도 같은 기준)
              if (manager || n.authorId == auth.user?.id)
                IconButton(icon: const Icon(Icons.edit_outlined, size: 20), tooltip: tr('고치기'), onPressed: () => _open(context, n)),
            ]),
            Text(n.body, style: const TextStyle(fontSize: 14, height: 1.5)),
          ],
        ],
      ),
    );
  }
}

/// 입력 시트 틀 — 저장에 실패하면 닫지 않고 오류를 보여 줘서 쓰던 글이 남는다
class _FormSheet extends StatelessWidget {
  const _FormSheet({required this.title, this.error, required this.busy, required this.onSave, this.onDelete, required this.children});
  final String title;
  final String? error;
  final bool busy;
  final VoidCallback onSave;
  final VoidCallback? onDelete;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            ...children,
            if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: AppColors.error))),
            const SizedBox(height: 16),
            FilledButton(onPressed: busy ? null : onSave, child: Text(tr('저장'))),
            if (onDelete != null)
              TextButton(onPressed: busy ? null : onDelete, child: Text(tr('삭제'), style: const TextStyle(color: AppColors.error))),
          ]),
        ),
      );
}

class _HealthSheet extends ConsumerStatefulWidget {
  const _HealthSheet({required this.id, required this.initial});
  final String id;
  final StudentHealth initial;

  @override
  ConsumerState<_HealthSheet> createState() => _HealthSheetState();
}

class _HealthSheetState extends ConsumerState<_HealthSheet> {
  late final _allergies = TextEditingController(text: widget.initial.allergies);
  late final _conditions = TextEditingController(text: widget.initial.conditions);
  late final _notes = TextEditingController(text: widget.initial.notes);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _allergies.dispose();
    _conditions.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).dio.put<void>(
        'students/${widget.id}/health',
        data: {'allergies': _allergies.text, 'conditions': _conditions.text, 'notes': _notes.text},
      );
      if (!mounted) return;
      ref.invalidate(studentHealthProvider(widget.id));
      // 반 출결 화면의 알레르기 주의 배너도 다시 읽는다
      ref.invalidate(healthAlertsProvider);
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  Widget _field(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(controller: c, maxLength: 500, minLines: 1, maxLines: 4, decoration: InputDecoration(labelText: label)),
      );

  @override
  Widget build(BuildContext context) => _FormSheet(
        title: tr('건강·알레르기'),
        error: _error,
        busy: _busy,
        onSave: _save,
        children: [_field(_allergies, tr('알레르기')), _field(_conditions, tr('지병·복용 약')), _field(_notes, tr('참고 사항'))],
      );
}

class _CounselSheet extends ConsumerStatefulWidget {
  const _CounselSheet({required this.studentId, this.note});
  final String studentId;
  final CounselNote? note;

  @override
  ConsumerState<_CounselSheet> createState() => _CounselSheetState();
}

class _CounselSheetState extends ConsumerState<_CounselSheet> {
  late final _body = TextEditingController(text: widget.note?.body);
  late DateTime _date = widget.note?.occurredOn ?? DateUtils.dateOnly(DateTime.now());
  late bool _visible = widget.note?.parentVisible ?? false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() call) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await call();
      if (!mounted) return;
      ref.invalidate(studentCounselNotesProvider(widget.studentId));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  void _save() {
    final body = _body.text.trim();
    if (body.isEmpty) {
      setState(() => _error = tr('상담 내용을 적어 주세요.'));
      return;
    }
    final dio = ref.read(apiClientProvider).dio;
    final data = {'occurredOn': DateFormat('yyyy-MM-dd').format(_date), 'body': body, 'parentVisible': _visible};
    final note = widget.note;
    _run(() => note == null
        ? dio.post<void>('students/${widget.studentId}/counsel-notes', data: data)
        : dio.put<void>('counsel-notes/${note.id}', data: data));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(tr('이 상담일지를 삭제할까요? 되돌릴 수 없습니다.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('취소'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('삭제'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final dio = ref.read(apiClientProvider).dio;
    await _run(() => dio.delete<void>('counsel-notes/${widget.note!.id}'));
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _date.isAfter(now) ? now : _date, firstDate: DateTime(2000), lastDate: now);
    if (d != null && mounted) setState(() => _date = d);
  }

  @override
  Widget build(BuildContext context) => _FormSheet(
        title: widget.note == null ? tr('상담일지 쓰기') : tr('상담일지 고치기'),
        error: _error,
        busy: _busy,
        onSave: _save,
        onDelete: widget.note == null ? null : _delete,
        children: [
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text(tr('상담일 {0}', [DateFormat('yyyy.MM.dd').format(_date)])),
          ),
          const SizedBox(height: 12),
          TextField(controller: _body, maxLength: 3000, minLines: 5, maxLines: 12, decoration: InputDecoration(labelText: tr('상담 내용'), alignLabelWithHint: true)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('학부모에게 공개')),
            subtitle: Text(tr('켜면 학부모앱의 상담 기록에 보입니다.')),
            value: _visible,
            onChanged: (v) => setState(() => _visible = v),
          ),
        ],
      );
}
