import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';

/// AUTH-004 비밀번호 찾기 (교사앱) — 가입 이메일로 임시 비밀번호를 받는다.
/// 임시 비밀번호로 로그인하면 바로 비밀번호 변경 화면(AUTH-005)으로 간다.
/// 학부모 계정은 이메일이 없어(휴대폰 번호가 아이디) SMS 인증이 생기기 전까지 쓸 수 없다.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});

  /// 로그인 화면에 입력해 둔 이메일
  final String email;

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  bool get _valid => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());

  Future<void> _submit() async {
    if (!_valid || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).requestTemporaryPassword(_email.text.trim());
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('비밀번호 찾기'))),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: _sent ? _done(context) : _form(),
        ),
      );

  List<Widget> _form() => [
        Text(
          tr('가입한 이메일로 임시 비밀번호를 보내 드려요. 기존 비밀번호는 더 이상 쓸 수 없고 로그인된 기기는 모두 로그아웃됩니다.'),
          style: const TextStyle(height: 1.5, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(labelText: tr('이메일')),
        ),
        if (_error != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: AppColors.error))),
        const SizedBox(height: 24),
        FilledButton(onPressed: _valid && !_busy ? _submit : null, child: Text(tr('임시 비밀번호 받기'))),
      ];

  // 가입 여부는 서버가 알려 주지 않으므로 "가입된 이메일이면" 으로 안내한다
  List<Widget> _done(BuildContext context) => [
        const SizedBox(height: 40),
        const Icon(Icons.mark_email_read_outlined, size: 48, color: AppColors.success),
        const SizedBox(height: 16),
        Text(
          tr('{0} 이(가) 가입된 이메일이면 임시 비밀번호를 보냈어요. 메일이 안 보이면 스팸함도 확인해 주세요.', [_email.text.trim()]),
          textAlign: TextAlign.center,
          style: const TextStyle(height: 1.5),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('로그인으로 돌아가기'))),
      ];
}
