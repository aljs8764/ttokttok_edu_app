import 'package:flutter_test/flutter_test.dart';
import 'package:ttokttok_app/features/teacher/student_detail_screen.dart';

void main() {
  test('원생 상세 — 지금 다니는 반만, 가려진 번호로는 전화할 수 없다', () {
    final s = StudentDetail.fromJson({
      'student': {
        'id': 's1', 'name': '김하늘', 'birthDate': '2019-03-02', 'grade': null, 'status': 'ACTIVE', 'classroomIds': ['c2'],
        'guardians': [
          {'id': 'g1', 'phone': '010-****-5678', 'relation': '모', 'isPrimary': true, 'linkStatus': 'LINKED'},
          {'id': 'g2', 'phone': '010-1234-5678', 'relation': null, 'isPrimary': false, 'linkStatus': 'PENDING'},
        ],
      },
      'memo': null,
      'classHistory': [
        {'classroomId': 'c2', 'classroomName': '햇님반', 'fromDate': '2026-09-01', 'toDate': null},
        {'classroomId': 'c1', 'classroomName': '달님반', 'fromDate': '2026-03-02', 'toDate': '2026-08-31'},
      ],
      'statusHistory': <dynamic>[],
      'siblings': [
        {'studentId': 's2', 'name': '김바다'},
      ],
    });
    expect(s.classNames, ['햇님반']);
    expect(s.siblings, ['김바다']);
    expect(s.guardians.map((g) => g.callable), [false, true]);
    expect(s.guardians.map((g) => g.linked), [true, false]);
  });
}
