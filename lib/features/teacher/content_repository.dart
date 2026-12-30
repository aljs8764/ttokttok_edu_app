import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../comm/comm_models.dart' show Album;
import '../parent/models.dart' show FileAttachment;
import 'content_models.dart';

/// 교사앱 알림장(NTC)·행사(EVT) API. 교사는 본인이 만든 것만 내려온다 (원장·실장은 기관 전체).
class ContentRepository {
  ContentRepository(this._api);

  final ApiClient _api;
  Dio get _dio => _api.dio;

  static const _maxFileMb = 20;
  static const _maxAlbumMb = 100;

  /// CLS-005 고른 반들의 가장 최근 진도·숙제 문구 (알림장 본문에 붙인다). 기록이 없으면 빈 문자열
  Future<String> progressQuote(List<String> classIds) => _call(() async {
        final r = await _dio.post<Map<String, dynamic>>('curriculum/quote', data: {'classroomIds': classIds});
        return (r.data!['text'] as String).trim();
      });

  // ───────── 알림장 ─────────

  Future<PageOf<TeacherNotice>> notices(int page, {NoticeKind? kind, NoticeStatus? status}) => _call(() async {
        final r = await _dio.get<Map<String, dynamic>>('notices', queryParameters: {
          'page': page,
          'size': 20,
          if (kind != null) 'kind': kind.api,
          if (status != null) 'status': status.api,
        });
        return PageOf.fromJson(r.data!, TeacherNotice.fromJson);
      });

  Future<TeacherNotice> notice(String id) => _call(() async {
        final r = await _dio.get<Map<String, dynamic>>('notices/$id');
        return TeacherNotice.fromJson(r.data!);
      });

  /// 작성 + 즉시/예약 발송. 네트워크 오류면 같은 Idempotency-Key 로 다시 보내 중복 발송을 막는다.
  Future<TeacherNotice> createNotice(NoticeDraft d) =>
      _write('notices', d.toJson(), TeacherNotice.fromJson);

  /// 예약 건 수정 (발송 후엔 불가)
  Future<TeacherNotice> updateNotice(String id, NoticeDraft d) => _call(() async {
        final r = await _dio.patch<Map<String, dynamic>>('notices/$id', data: d.toJson());
        return TeacherNotice.fromJson(r.data!);
      });

  Future<TeacherNotice> cancelNotice(String id) => _call(() async {
        final r = await _dio.post<Map<String, dynamic>>('notices/$id/cancel');
        return TeacherNotice.fromJson(r.data!);
      });

  Future<NoticeReceipts> receipts(String id) => _call(() async {
        final r = await _dio.get<Map<String, dynamic>>('notices/$id/receipts');
        return NoticeReceipts.fromJson(r.data!);
      });

  /// NTC-006 미열람자만 재푸시. 응답: 대상 원생 수·푸시 받은 보호자 수
  Future<({int students, int pushRecipients})> resendUnread(String id) => _call(() async {
        final r = await _dio.post<Map<String, dynamic>>('notices/$id/resend-unread');
        return (students: (r.data!['students'] as num).toInt(), pushRecipients: (r.data!['pushRecipients'] as num).toInt());
      });

  // ───────── 행사 ─────────

  Future<PageOf<SchoolEvent>> events({required bool upcoming, required int page}) => _call(() async {
        final r = await _dio.get<Map<String, dynamic>>('events', queryParameters: {'upcoming': upcoming, 'page': page, 'size': 20});
        return PageOf.fromJson(r.data!, SchoolEvent.fromJson);
      });

  Future<SchoolEvent> createEvent(EventDraft d) =>
      _write('events', d.toCreateJson(), SchoolEvent.fromJson);

  Future<SchoolEvent> updateEvent(String id, EventDraft d) => _call(() async {
        final r = await _dio.patch<Map<String, dynamic>>('events/$id', data: d.toUpdateJson());
        return SchoolEvent.fromJson(r.data!);
      });

  Future<SchoolEvent> cancelEvent(String id) => _call(() async {
        final r = await _dio.post<Map<String, dynamic>>('events/$id/cancel');
        return SchoolEvent.fromJson(r.data!);
      });

  Future<EventSummary> eventSummary(String id) => _call(() async {
        final r = await _dio.get<Map<String, dynamic>>('events/$id/summary');
        return EventSummary.fromJson(r.data!);
      });

  /// EVT-004 수동 독촉 (30분 쿨타임). 응답: 푸시 대상 보호자 수
  Future<int> remindEvent(String id) => _call(() async {
        final r = await _dio.post<Map<String, dynamic>>('events/$id/remind');
        return (r.data!['pushRecipients'] as num).toInt();
      });

  /// 행사 명단 엑셀(학생명·반·응답·사유·응답시각)을 임시 폴더에 내려받아 파일 경로를 돌려준다
  Future<String> downloadEventResponses(String id, String title) => _call(() async {
        final r = await _dio.get<List<int>>('events/$id/responses.xlsx', options: Options(responseType: ResponseType.bytes));
        final safe = title.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/${safe.isEmpty ? tr('행사') : safe}_${tr('명단')}.xlsx');
        await file.writeAsBytes(r.data!, flush: true);
        return file.path;
      });

  // ───────── 앨범 (NTC-011) ─────────

  /// 최근 50개. 교사는 본인이 올린 것만, 원장·실장은 기관 전체
  Future<List<Album>> albums() => _call(() async {
        final r = await _dio.get<List<dynamic>>('albums', queryParameters: {'size': 50});
        return [for (final j in r.data!) Album.fromJson(j as Map<String, dynamic>)];
      });

  Future<Album> album(String id) => _call(() async {
        final r = await _dio.get<Map<String, dynamic>>('albums/$id');
        return Album.fromJson(r.data!);
      });

  Future<Album> createAlbum({required String title, String? description, required List<String> fileIds, required List<Target> targets}) =>
      _write('albums', {'title': title, 'description': description, 'files': fileIds, 'targets': [for (final t in targets) t.toRequest()]}, Album.fromJson);

  Future<void> deleteAlbum(String id) => _call(() => _dio.delete<dynamic>('albums/$id'));

  // ───────── 대상 선택·첨부 ─────────

  /// 이름·보호자 번호 뒷 4자리로 재원생 검색
  Future<List<StudentRef>> searchStudents(String keyword) => _call(() async {
        final r = await _dio.get<Map<String, dynamic>>('students', queryParameters: {'keyword': keyword, 'status': 'ACTIVE', 'size': 20});
        return (r.data!['items'] as List).map((e) => StudentRef.fromJson(e as Map<String, dynamic>)).toList();
      });

  /// 스펙 8장 파일 흐름: presign → S3 로 직접 PUT → complete. 파일 본문은 API 서버를 거치지 않는다.
  Future<FileAttachment> uploadNoticeImage(XFile picked) => uploadNoticeFile(picked.path, picked.name);

  /// 사진·PDF 공통. 형식은 파일 이름 확장자로 판단한다.
  Future<FileAttachment> uploadNoticeFile(String path, String name) => _upload(path, name, purpose: 'NOTICE_ATTACHMENT', maxMb: _maxFileMb, mime: _mimeOf(name));

  /// 앨범 사진·영상. 서버가 받지 않는 형식(3gp·webm 등)은 올리기 전에 알린다.
  Future<FileAttachment> uploadAlbumMedia(XFile picked) async {
    final mime = albumMime(picked.name);
    if (mime == null) throw ApiException(400, 'INVALID_FILE_TYPE', tr('사진(jpg·png·heic)이나 영상(mp4·mov)만 올릴 수 있습니다'));
    return _upload(picked.path, picked.name, purpose: 'ALBUM_MEDIA', maxMb: _maxAlbumMb, mime: mime);
  }

  Future<FileAttachment> _upload(String path, String name, {required String purpose, required int maxMb, required String mime}) => _call(() async {
        final file = File(path);
        final size = await file.length();
        if (size > maxMb * 1024 * 1024) throw ApiException(400, 'FILE_TOO_LARGE', tr('{0}MB 이하 파일만 올릴 수 있습니다', [maxMb]));

        final presign = await _dio.post<Map<String, dynamic>>('files/presign', data: {
          'purpose': purpose,
          'filename': name,
          'mime': mime,
          'size': size,
        });
        final fileId = presign.data!['fileId'] as String;
        final upload = presign.data!['upload'] as Map<String, dynamic>;

        // 서명된 헤더는 서버가 준 그대로 보낸다 (Content-Type 이 서명에 들어 있을 수 있음)
        final headers = <String, dynamic>{
          for (final e in ((upload['headers'] as Map?) ?? const {}).entries) e.key.toString(): e.value is List ? (e.value as List).join(',') : e.value.toString(),
          Headers.contentLengthHeader: size.toString(),
        };
        final hasContentType = headers.keys.any((k) => k.toLowerCase() == 'content-type');
        try {
          await Dio().request<void>(
            upload['url'] as String,
            data: file.openRead(),
            options: Options(method: (upload['method'] as String?) ?? 'PUT', headers: headers, contentType: hasContentType ? null : mime),
          );
        } on DioException catch (e) {
          if (e.response == null) rethrow; // 네트워크 오류는 공통 메시지로
          throw ApiException(e.response!.statusCode, 'UPLOAD_FAILED', tr('파일 업로드에 실패했습니다 ({0})', [e.response!.statusCode]));
        }

        final done = await _dio.post<Map<String, dynamic>>('files/$fileId/complete');
        return FileAttachment.fromJson(done.data!);
      });

  static String? albumMime(String name) => switch (name.toLowerCase().split('.').last) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'heic' => 'image/heic',
        'mp4' => 'video/mp4',
        'mov' => 'video/quicktime',
        _ => null,
      };

  static String _mimeOf(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.heic')) return 'image/heic';
    if (n.endsWith('.pdf')) return 'application/pdf';
    return 'image/jpeg';
  }

  /// 보냈는지 알 수 없게 끝난 작성 요청의 키 (경로+본문 → 키)
  final _unsettled = <String, String>{};

  /// 작성(POST). 응답을 못 받으면 같은 Idempotency-Key 로 최대 3번 (0.5s, 1s 간격) — 서버가 이미 처리했으면 그 결과를 돌려준다.
  /// 그래도 실패해 사용자가 같은 내용으로 다시 눌러도 같은 키를 써서 학부모에게 두 번 가지 않게 한다.
  Future<T> _write<T>(String path, Map<String, dynamic> body, T Function(Map<String, dynamic>) parse) async {
    final slot = '$path ${jsonEncode(body)}';
    final key = _unsettled.putIfAbsent(slot, ApiClient.newIdempotencyKey);
    for (var attempt = 0;; attempt++) {
      try {
        final r = await _dio.post<Map<String, dynamic>>(path, data: body, options: Options(headers: {'Idempotency-Key': key}));
        _unsettled.remove(slot);
        return parse(r.data!);
      } catch (e) {
        final err = ApiException.from(e);
        // 5xx 는 중간 서버가 끊은 것일 수 있어(서버는 처리했을 수 있음) 키를 남긴다
        if ((err.status ?? 500) < 500) _unsettled.remove(slot);
        if (!err.isNetwork || attempt >= 2) throw err;
        await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      }
    }
  }

  Future<T> _call<T>(Future<T> Function() f) async {
    try {
      return await f();
    } catch (e) {
      throw ApiException.from(e);
    }
  }
}

final contentRepositoryProvider = Provider<ContentRepository>((ref) => ContentRepository(ref.watch(apiClientProvider)));
