import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/theme.dart';
import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';
import '../../core/widgets/attachment_tile.dart' show fileSizeLabel;
import '../parent/models.dart' show FileAttachment;
import 'content_repository.dart';

/// 사진(카메라 / 앨범)·PDF 첨부 (합쳐서 최대 [max]개, 파일당 20MB). 고르는 즉시 업로드하고 파일 id 만 폼에 남긴다.
/// [album] 이면 PDF 대신 영상을 고를 수 있다 (파일당 100MB).
class AttachmentField extends ConsumerStatefulWidget {
  const AttachmentField({super.key, required this.value, required this.onChanged, this.onUploading, this.max = 10, this.enabled = true, this.album = false});

  final List<FileAttachment> value;
  final ValueChanged<List<FileAttachment>> onChanged;

  /// 올리는 중인지 — 폼은 그동안 보내기를 막아 올리던 파일이 빠진 채 나가지 않게 한다
  final ValueChanged<bool>? onUploading;
  final int max;
  final bool enabled;
  final bool album;

  @override
  ConsumerState<AttachmentField> createState() => _AttachmentFieldState();
}

class _AttachmentFieldState extends ConsumerState<AttachmentField> {
  final _picker = ImagePicker();
  int _uploading = 0;
  String? _error;

  int get _remaining => widget.max - widget.value.length;

  Future<void> _pick(ImageSource source) async {
    setState(() => _error = null);
    final List<XFile> picked;
    try {
      if (source == ImageSource.camera) {
        final f = await _picker.pickImage(source: ImageSource.camera, imageQuality: 85, maxWidth: 2048);
        picked = f == null ? const [] : [f];
      } else {
        final all = widget.album
            ? await _picker.pickMultipleMedia(imageQuality: 85, maxWidth: 2048)
            : await _picker.pickMultiImage(imageQuality: 85, maxWidth: 2048);
        picked = all.take(_remaining).toList();
      }
    } catch (_) {
      if (mounted) setState(() => _error = tr('사진을 불러오지 못했습니다. 카메라·사진 접근 권한을 확인하세요'));
      return;
    }
    final repo = ref.read(contentRepositoryProvider);
    await _upload([for (final f in picked) (name: f.name, send: () => widget.album ? repo.uploadAlbumMedia(f) : repo.uploadNoticeImage(f))]);
  }

  /// 하나씩 올린다. 실패한 파일은 이름과 이유를 보여 주고 나머지는 계속 올린다.
  Future<void> _upload(List<({String name, Future<FileAttachment> Function() send})> files) async {
    if (files.isEmpty || !mounted) return;
    setState(() => _uploading = files.length);
    widget.onUploading?.call(true);
    final done = <FileAttachment>[];
    for (final f in files) {
      try {
        done.add(await f.send());
      } catch (e) {
        if (mounted) setState(() => _error = '${f.name}: ${errorMessage(e)}');
      }
      if (!mounted) return;
      setState(() => _uploading--);
    }
    if (done.isNotEmpty) widget.onChanged([...widget.value, ...done]);
    widget.onUploading?.call(false);
  }

  Future<void> _pickPdf() async {
    setState(() => _error = null);
    final FilePickerResult? res;
    try {
      res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], allowMultiple: true);
    } catch (_) {
      if (mounted) setState(() => _error = tr('파일을 불러오지 못했습니다'));
      return;
    }
    final files = (res?.files ?? const []).where((f) => f.path != null).take(_remaining).toList();
    final repo = ref.read(contentRepositoryProvider);
    await _upload([for (final f in files) (name: f.name, send: () => repo.uploadNoticeFile(f.path!, f.name))]);
  }

  void _showSources() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(tr('사진 찍기')),
            onTap: () {
              Navigator.pop(ctx);
              _pick(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(widget.album ? tr('사진·영상 고르기') : tr('앨범에서 고르기')),
            onTap: () {
              Navigator.pop(ctx);
              _pick(ImageSource.gallery);
            },
          ),
          if (!widget.album)
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: Text(tr('PDF 파일 고르기')),
              onTap: () {
                Navigator.pop(ctx);
                _pickPdf();
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canAdd = widget.enabled && _uploading == 0 && _remaining > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: canAdd ? _showSources : null,
            icon: const Icon(Icons.attach_file, size: 18),
            label: Text(widget.album ? tr('사진·영상 추가') : tr('사진·PDF 첨부')),
          ),
          const SizedBox(width: 12),
          Text('${widget.value.length}/${widget.max}', style: const TextStyle(color: AppColors.textSecondary)),
        ]),
        if (widget.value.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              for (final f in widget.value)
                InputChip(
                  avatar: Icon(f.mime.startsWith('video/') ? Icons.videocam_outlined : (f.name.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_outlined : Icons.image_outlined), size: 18),
                  label: Text('${f.name} · ${fileSizeLabel(f.size)}', overflow: TextOverflow.ellipsis),
                  onDeleted: widget.enabled ? () => widget.onChanged(widget.value.where((x) => x.id != f.id).toList()) : null,
                ),
            ]),
          ),
        if (_uploading > 0) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: const TextStyle(color: AppColors.warning))),
      ],
    );
  }
}
