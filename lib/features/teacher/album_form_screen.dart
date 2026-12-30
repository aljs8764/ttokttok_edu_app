import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';
import '../parent/models.dart' show FileAttachment;
import 'attachment_field.dart';
import 'content_models.dart';
import 'content_providers.dart';
import 'content_repository.dart';
import 'target_picker.dart';

/// NTC-011 앨범 올리기 — 사진·영상을 고른 반·원생의 학부모에게만 공개하고 푸시를 보낸다.
class AlbumFormScreen extends ConsumerStatefulWidget {
  const AlbumFormScreen({super.key});

  @override
  ConsumerState<AlbumFormScreen> createState() => _AlbumFormScreenState();
}

class _AlbumFormScreenState extends ConsumerState<AlbumFormScreen> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  List<Target> _targets = [];
  List<FileAttachment> _files = [];
  bool _uploading = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  bool get _valid => _title.text.trim().isNotEmpty && _files.isNotEmpty && _targets.isNotEmpty && !_uploading;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final description = _description.text.trim();
      final album = await ref.read(contentRepositoryProvider).createAlbum(
            title: _title.text.trim(),
            description: description.isEmpty ? null : description,
            fileIds: [for (final f in _files) f.id],
            targets: _targets,
          );
      if (!mounted) return;
      ref.invalidate(staffAlbumsProvider);
      messenger.showSnackBar(SnackBar(content: Text(tr('학부모 앱으로 보냈습니다'))));
      context.pushReplacement('/albums/${album.id}');
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_busy;
    return Scaffold(
      appBar: AppBar(title: Text(tr('앨범 올리기'))),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            AttachmentField(
              album: true,
              max: 30,
              value: _files,
              enabled: enabled,
              onChanged: (v) => setState(() => _files = v),
              onUploading: (v) => setState(() => _uploading = v),
            ),
            const Divider(height: 32),
            TargetPicker(value: _targets, enabled: enabled, onChanged: (t) => setState(() => _targets = t)),
            const Divider(height: 32),
            TextField(
              controller: _title,
              enabled: enabled,
              maxLength: 100,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('제목')),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              enabled: enabled,
              maxLength: 1000,
              minLines: 2,
              maxLines: 6,
              decoration: InputDecoration(labelText: tr('설명 (선택)'), alignLabelWithHint: true),
            ),
            const SizedBox(height: 8),
            Text(
              tr('고른 반·원생의 학부모 앱에만 보이고 푸시가 갑니다.'),
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: AppColors.error))),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _valid && !_busy ? _submit : null,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(tr('올리고 알림 보내기')),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
