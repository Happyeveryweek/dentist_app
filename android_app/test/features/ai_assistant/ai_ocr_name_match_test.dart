import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OCR 姓名模糊匹配', () {
    test('樊拽斗 能命中库中 樊挖斗（编辑距离 1）', () {
      expect(isOcrConfusedPatientName('樊拽斗', '樊挖斗'), isTrue);
      expect(isSimilarPatientName('樊拽斗', '樊挖斗'), isFalse);
      expect(patientNameEditDistance('樊拽斗', '樊挖斗'), 1);
      expect(samePatientSurname('樊拽斗', '樊挖斗'), isTrue);
    });

    test('地址一致时高置信自动关联为 unique', () {
      const stored = PatientCandidate(
        id: 11,
        name: '樊挖斗',
        gender: '男',
        age: 40,
        address: '大樊庄',
        medicalRecordNumber: '1001',
      );
      final match = matchPatients(
        name: '樊拽斗',
        address: '大樊庄',
        sameName: const [],
        similarNames: const [stored],
      );
      expect(match.kind, MatchKind.unique);
      expect(match.candidates.single.id, 11);
      expect(match.reason.contains('识别偏差'), isTrue);
      expect(match.reason.contains('自动关联'), isTrue);
    });

    test('仅姓名相近无地址电话时不自动关联，列出候选', () {
      const stored = PatientCandidate(
        id: 12,
        name: '樊挖斗',
        gender: '男',
        age: 40,
        address: '别的村',
      );
      final match = matchPatients(
        name: '樊拽斗',
        address: '大樊庄',
        sameName: const [],
        similarNames: const [stored],
      );
      expect(match.kind, MatchKind.many);
      expect(match.candidates.map((c) => c.id), [12]);
      expect(match.reason.contains('识别偏差'), isTrue);
    });

    test('两字名即使地址相同也不自动关联', () {
      const stored = PatientCandidate(
        id: 13,
        name: '张伟',
        gender: '男',
        age: 30,
        address: '东街',
      );
      final match = matchPatients(
        name: '张纬',
        address: '东街',
        sameName: const [],
        similarNames: const [stored],
      );
      expect(isOcrConfusedPatientName('张纬', '张伟'), isTrue);
      expect(match.kind, MatchKind.many);
    });

    test('完全不同的名字不进 OCR 候选', () {
      expect(isOcrConfusedPatientName('樊拽斗', '李挖斗'), isFalse);
      expect(isOcrConfusedPatientName('樊拽斗', '樊挖斗子'), isFalse);
      final match = matchPatients(
        name: '樊拽斗',
        address: '大樊庄',
        sameName: const [],
        similarNames: const [
          PatientCandidate(
            id: 1,
            name: '李挖斗',
            gender: '男',
            age: 1,
            address: '大樊庄',
          ),
        ],
      );
      expect(match.kind, MatchKind.none);
    });

    test('加编号相近仍走原规则，不被 OCR 抢走', () {
      const numbered = PatientCandidate(
        id: 2,
        name: '王测试1',
        gender: '女',
        age: 30,
      );
      final match = matchPatients(
        name: '王测试',
        sameName: const [],
        similarNames: const [numbered],
      );
      expect(match.kind, MatchKind.many);
      expect(match.reason.contains('编号'), isTrue);
      expect(isOcrConfusedPatientName('王测试', '王测试1'), isFalse);
    });

    test('王喜如→王喜妞：等长差一字且地址相同，排在仅姓名相近前面并可自动关联', () {
      expect(isOcrConfusedPatientName('王喜如', '王喜妞'), isTrue);
      const target = PatientCandidate(
        id: 90,
        name: '王喜妞',
        gender: '女',
        age: 72,
        address: '杨湾',
        medicalRecordNumber: '2201',
      );
      const weak = [
        PatientCandidate(
          id: 1,
          name: '王喜梅',
          gender: '女',
          age: 0,
          address: '吴陈',
        ),
        PatientCandidate(
          id: 2,
          name: '王喜娥',
          gender: '女',
          age: 0,
          address: '前洼王',
        ),
        PatientCandidate(
          id: 3,
          name: '王喜来',
          gender: '男',
          age: 0,
          address: '古城寨',
        ),
        PatientCandidate(
          id: 4,
          name: '王喜莲',
          gender: '女',
          age: 0,
          address: '屯孙',
          phone: '15937144055',
        ),
      ];
      final match = matchPatients(
        name: '王喜如',
        gender: '女',
        address: '杨湾',
        sameName: const [],
        similarNames: const [target, ...weak],
      );
      // 多位 OCR 相近里只有王喜妞地址对上 → 高置信自动关联
      expect(match.kind, MatchKind.unique);
      expect(match.candidates.single.id, 90);
      expect(match.candidates.single.name, '王喜妞');
    });

    test('多维打分：地址相同的等长错字排在仅姓名相近前面', () {
      const target = PatientCandidate(
        id: 90,
        name: '王喜妞',
        gender: '女',
        age: 72,
        address: '杨湾',
      );
      const weakA = PatientCandidate(
        id: 1,
        name: '王喜梅',
        gender: '女',
        age: 0,
        address: '吴陈',
      );
      const weakB = PatientCandidate(
        id: 2,
        name: '王喜娥',
        gender: '女',
        age: 0,
        address: '前洼王',
      );
      final ranked = rankPatientCandidates(
        paperName: '王喜如',
        gender: '女',
        address: '杨湾',
        candidates: const [weakA, weakB, target],
      );
      expect(ranked.first.id, 90);
      expect(
        patientSimilarityScore(
          paperName: '王喜如',
          candidate: target,
          gender: '女',
          address: '杨湾',
        ),
        greaterThan(
          patientSimilarityScore(
            paperName: '王喜如',
            candidate: weakA,
            gender: '女',
            address: '杨湾',
          ),
        ),
      );
    });

    test('两位都地址对上时不自动关联，但按多维分排序', () {
      const a = PatientCandidate(
        id: 10,
        name: '王喜妞',
        gender: '女',
        age: 72,
        address: '杨湾',
      );
      const b = PatientCandidate(
        id: 11,
        name: '王喜茹',
        gender: '女',
        age: 60,
        address: '杨湾村',
      );
      final match = matchPatients(
        name: '王喜如',
        gender: '女',
        address: '杨湾',
        sameName: const [],
        similarNames: const [b, a],
      );
      expect(match.kind, MatchKind.many);
      expect(match.candidates.map((c) => c.id).toList(), [10, 11]);
    });
  });
}
