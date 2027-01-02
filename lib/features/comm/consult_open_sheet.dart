import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../../core/widgets/date_time_field.dart';

// NTC-008 교사앱에서 내 상담 시간 열기. 다른 선생님 몫은 관리자 웹에서 연다.
// 서버는 이미 연 상담과 겹치는 시간을 빼고 나머지만 연다. API: POST /consult-slots

/// 첫 시작 시각부터 [minutes]분씩 [count]번, 사이에 [breakMinutes]분 쉰다
List<(DateTime, DateTime)> consultTimes(DateTime start, {required int minutes, required int count, required int breakMinutes}) => [
      for (var i = 0; i < count; i++)
        (
          start.add(Duration(minutes: i * (minutes + breakMinutes))),
          start.add(Duration(minutes: i * (minutes + breakMinutes) + minutes)),
        ),
    ];

/// 열고 나면 (연 개수, 겹쳐서 빠진 개수)를 돌려주고 닫힌다
class ConsultOpenSheet extends ConsumerStatefulWidget {
  const ConsultOpenSheet({super.key, this.initialStart});

  final DateTime? initialStart;

  @override
  ConsumerState<ConsultOpenSheet> createState() => _ConsultOpenSheetState();
}

class _ConsultOpenSheetState extends ConsumerState<ConsultOpenSheet> {
  static final _hm = DateFormat('HH:mm');

  late DateTime _start = widget.initialStart ?? _tomorrowAt16();
  int _minutes = 20, _count = 4, _break = 10;
  String _mode = 'IN_PERSON';
  final _location = TextEditingController();
  bool _busy = false;
  String? _error;

  static DateTime _tomorrowAt16() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + 1, 16);
  }

  @override
  void dispose() {
    _location.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final asked = _count;
    final location = _location.text.trim();
    try {
      final r = await ref.read(apiClientProvider).dio.post<List<dynamic>>('consult-slots', data: {
        'date': DateFormat('yyyy-MM-dd', 'en').format(_start),
        'startTime': _hm.format(_start),
        'minutes': _minutes,
        'count': asked,
        'breakMinutes': _break,
        'mode': _mode,
        'location': location.isEmpty ? null : location,
      });
      final opened = r.data?.length ?? 0;
      if (mounted) Navigator.pop(context, (opened, asked - opened));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  Widget _number(String label, int value, List<int> options, String Function(int) text, ValueChanged<int> onChanged) => Expanded(
        child: DropdownButtonFormField<int>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [for (final o in options) DropdownMenuItem(value: o, child: Text(text(o)))],
          onChanged: _busy ? null : (v) => setState(() => onChanged(v ?? value)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final times = consultTimes(_start, minutes: _minutes, count: _count, breakMinutes: _break);
    String minutes(int v) => tr('{0}분', [v]);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('상담 시간 열기'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(tr('열어 두면 담당 학부모가 앱에서 시간을 골라 예약합니다.'), style: const TextStyle(color: AppColors.textSecondary)),
        const SizedBox(height: 16),
        DateTimeField(
          label: tr('첫 상담 시작'),
          value: _start,
          first: DateTime.now(),
          last: DateTime.now().add(const Duration(days: 90)),
          enabled: !_busy,
          onChanged: (v) => setState(() => _start = v),
        ),
        const SizedBox(height: 12),
        Row(children: [
          _number(tr('상담 길이'), _minutes, const [10, 15, 20, 30, 40, 50, 60], minutes, (v) => _minutes = v),
          const SizedBox(width: 8),
          _number(tr('횟수'), _count, [for (var i = 1; i <= 12; i++) i], (v) => tr('{0}번', [v]), (v) => _count = v),
          const SizedBox(width: 8),
          _number(tr('쉬는 시간'), _break, const [0, 5, 10, 15, 20, 30], minutes, (v) => _break = v),
        ]),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'IN_PERSON', label: Text(tr('대면'))),
            ButtonSegment(value: 'PHONE', label: Text(tr('전화'))),
            ButtonSegment(value: 'VIDEO', label: Text(tr('화상'))),
          ],
          selected: {_mode},
          onSelectionChanged: _busy ? null : (v) => setState(() => _mode = v.first),
        ),
        const SizedBox(height: 12),
        TextField(controller: _location, enabled: !_busy, maxLength: 100, decoration: InputDecoration(labelText: tr('장소·안내 (선택)'))),
        Text(
          tr('열리는 시간: {0}', [times.map((t) => '${_hm.format(t.$1)}~${_hm.format(t.$2)}').join(', ')]),
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: AppColors.error))),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(tr('{0}개 열기', [_count]))),
      ]),
    );
  }
}
