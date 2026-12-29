import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import 'teacher_dashboard.dart' show teacherTodayProvider;

// CLS-005 교사앱 진도·숙제: 최근 90일 목록, 쓰기·고치기·지우기, 교재 고르기·추가.
// 교재 이름 바꾸기·보관은 관리자 웹에서만 한다. 서버가 교사는 담당 반만 허용한다.
// API: GET·POST /classes/{id}/progress, PUT·DELETE /progress/{id}, GET·POST /classes/{id}/textbooks

final _iso = DateFormat('yyyy-MM-dd');

typedef Textbook = ({String id, String name});

class ProgressNote {
  const ProgressNote({required this.id, required this.date, this.textbook, required this.content, this.homework, required this.authorName});
  final String id, content, authorName;
  final DateTime date;

  /// 고른 뒤 보관된 교재일 수도 있어 이름까지 들고 있는다
  final Textbook? textbook;
  final String? homework;

  factory ProgressNote.fromJson(Map<String, dynamic> j) => ProgressNote(
        id: j['id'] as String,
        date: DateTime.parse(j['date'] as String),
        textbook: j['textbookId'] == null ? null : (id: j['textbookId'] as String, name: j['textbookName'] as String? ?? '-'),
        content: j['content'] as String,
        homework: j['homework'] as String?,
        authorName: j['authorName'] as String? ?? '',
      );
}

/// 고를 수 있는 교재 — 이미 고른 교재가 보관돼 목록에 없으면 앞에 붙인다 (고치기만 해도 교재가 지워지지 않게)
List<Textbook> textbookOptions(List<Textbook> active, Textbook? current) =>
    [if (current != null && !active.any((b) => b.id == current.id)) current, ...active];

final progressNotesProvider = FutureProvider.autoDispose.family<List<ProgressNote>, String>((ref, classId) async {
  final from = DateTime.now().subtract(const Duration(days: 90));
  final r = await ref.watch(apiClientProvider).dio.get<List<dynamic>>('classes/$classId/progress', queryParameters: {'from': _iso.format(from)});
  return [for (final j in r.data!) ProgressNote.fromJson(j as Map<String, dynamic>)];
});

final textbooksProvider = FutureProvider.autoDispose.family<List<Textbook>, String>((ref, classId) async {
  final r = await ref.watch(apiClientProvider).dio.get<List<dynamic>>('classes/$classId/textbooks');
  return [for (final j in r.data!.cast<Map<String, dynamic>>()) (id: j['id'] as String, name: j['name'] as String)];
});

/// 반의 최근 진도·숙제. [compose] 면 열자마자 쓰기 창을 띄운다 ('오늘 할 일'의 진도 미기록에서 올 때)
class ClassProgressScreen extends ConsumerStatefulWidget {
  const ClassProgressScreen({super.key, required this.classId, required this.className, this.compose = false});
  final String classId;
  final String className;
  final bool compose;

  @override
  ConsumerState<ClassProgressScreen> createState() => _ClassProgressScreenState();
}

class _ClassProgressScreenState extends ConsumerState<ClassProgressScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.compose) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _open();
      });
    }
  }

  void _open([ProgressNote? note]) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _ProgressSheet(classId: widget.classId, note: note),
      );

  @override
  Widget build(BuildContext context) {
    final notes = ref.watch(progressNotesProvider(widget.classId));
    final day = DateFormat(tr('M월 d일 (E)'), dateLocale());
    const secondary = TextStyle(fontSize: 13, color: AppColors.textSecondary);
    return Scaffold(
      appBar: AppBar(title: Text(tr('{0} 진도·숙제', [widget.className]))),
      floatingActionButton: FloatingActionButton.extended(onPressed: _open, icon: const Icon(Icons.edit_outlined), label: Text(tr('진도 쓰기'))),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(progressNotesProvider(widget.classId).future),
        child: notes.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [
            Padding(padding: const EdgeInsets.all(24), child: Text(errorMessage(e), textAlign: TextAlign.center)),
            Center(child: TextButton(onPressed: () => ref.invalidate(progressNotesProvider(widget.classId)), child: Text(tr('다시 시도')))),
          ]),
          data: (list) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              Text(tr('최근 90일 · 알림장 쓰기의 \'진도 불러오기\'로 본문에 붙일 수 있습니다.'), style: secondary),
              const SizedBox(height: 12),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 80),
                  child: Text(tr('기록된 진도가 없습니다.'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary)),
                ),
              for (final n in list)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    onTap: () => _open(n),
                    title: Text(n.content, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (n.homework != null) Text(tr('숙제: {0}', [n.homework])),
                      Text([day.format(n.date), if (n.textbook != null) n.textbook!.name, n.authorName].join(' · '), style: secondary),
                    ]),
                    trailing: const Icon(Icons.edit_outlined, size: 20, color: AppColors.muted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressSheet extends ConsumerStatefulWidget {
  const _ProgressSheet({required this.classId, this.note});
  final String classId;
  final ProgressNote? note;

  @override
  ConsumerState<_ProgressSheet> createState() => _ProgressSheetState();
}

class _ProgressSheetState extends ConsumerState<_ProgressSheet> {
  late final _content = TextEditingController(text: widget.note?.content);
  late final _homework = TextEditingController(text: widget.note?.homework);
  late DateTime _date = widget.note?.date ?? DateUtils.dateOnly(DateTime.now());
  late Textbook? _book = widget.note?.textbook;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _content.dispose();
    _homework.dispose();
    super.dispose();
  }

  /// 실패하면 창을 닫지 않아 쓰던 글이 남는다
  Future<void> _run(Future<void> Function() call) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await call();
      if (!mounted) return;
      ref.invalidate(progressNotesProvider(widget.classId));
      ref.invalidate(teacherTodayProvider); // '오늘 할 일'의 진도 미기록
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

  void _save() => _run(() async {
        final homework = _homework.text.trim();
        final body = {
          'date': _iso.format(_date),
          'textbookId': _book?.id,
          'content': _content.text.trim(),
          'homework': homework.isEmpty ? null : homework,
        };
        final dio = ref.read(apiClientProvider).dio;
        final note = widget.note;
        if (note == null) {
          await dio.post<dynamic>('classes/${widget.classId}/progress', data: body);
        } else {
          await dio.put<dynamic>('progress/${note.id}', data: body);
        }
      });

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(tr('이 진도 기록을 지울까요?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('취소'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('삭제'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => ref.read(apiClientProvider).dio.delete<dynamic>('progress/${widget.note!.id}'));
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    var first = now.subtract(const Duration(days: 365)), last = now.add(const Duration(days: 30));
    if (_date.isBefore(first)) first = _date;
    if (_date.isAfter(last)) last = _date;
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: first, lastDate: last);
    if (d != null && mounted) setState(() => _date = d);
  }

  Future<void> _addBook() async {
    final added = await showDialog<Textbook>(context: context, builder: (_) => _TextbookDialog(classId: widget.classId));
    if (added == null || !mounted) return;
    setState(() => _book = added);
    ref.invalidate(textbooksProvider(widget.classId));
  }

  @override
  Widget build(BuildContext context) {
    final books = textbookOptions(ref.watch(textbooksProvider(widget.classId)).valueOrNull ?? const [], _book);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.note == null ? tr('진도 쓰기') : tr('진도 고치기'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          InkWell(
            onTap: _busy ? null : _pickDate,
            child: InputDecorator(
              decoration: InputDecoration(labelText: tr('날짜'), suffixIcon: const Icon(Icons.event_outlined)),
              child: Text(DateFormat(tr('M월 d일 (E)'), dateLocale()).format(_date)),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                // 교재를 새로 추가하면 그 교재가 골라진 채로 다시 만든다
                key: ValueKey(_book?.id),
                value: _book?.id,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('교재 (선택)')),
                items: [
                  DropdownMenuItem<String>(value: null, child: Text(tr('(선택 안 함)'))),
                  for (final b in books) DropdownMenuItem(value: b.id, child: Text(b.name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: _busy
                    ? null
                    : (id) => setState(() {
                          _book = null;
                          for (final b in books) {
                            if (b.id == id) _book = b;
                          }
                        }),
              ),
            ),
            IconButton(tooltip: tr('교재 추가'), icon: const Icon(Icons.add), onPressed: _busy ? null : _addBook),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _content,
            maxLength: 500,
            minLines: 1,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: tr('진도'), hintText: tr('예: 3단원 분수의 덧셈 p.42~47')),
          ),
          TextField(controller: _homework, maxLength: 500, minLines: 1, maxLines: 4, decoration: InputDecoration(labelText: tr('숙제 (선택)'))),
          if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.error)),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy || _content.text.trim().isEmpty ? null : _save, child: Text(tr('저장'))),
          if (widget.note != null)
            TextButton(onPressed: _busy ? null : _delete, child: Text(tr('삭제'), style: const TextStyle(color: AppColors.error))),
        ]),
      ),
    );
  }
}

class _TextbookDialog extends ConsumerStatefulWidget {
  const _TextbookDialog({required this.classId});
  final String classId;

  @override
  ConsumerState<_TextbookDialog> createState() => _TextbookDialogState();
}

class _TextbookDialogState extends ConsumerState<_TextbookDialog> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(apiClientProvider).dio.post<Map<String, dynamic>>('classes/${widget.classId}/textbooks', data: {'name': _name.text.trim()});
      if (mounted) Navigator.of(context).pop<Textbook>((id: r.data!['id'] as String, name: r.data!['name'] as String));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('교재 추가')),
        content: TextField(
          controller: _name,
          autofocus: true,
          maxLength: 100,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: tr('교재 이름'), errorText: _error, errorMaxLines: 3),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: Text(tr('취소'))),
          FilledButton(onPressed: _busy || _name.text.trim().isEmpty ? null : _add, child: Text(tr('추가'))),
        ],
      );
}
