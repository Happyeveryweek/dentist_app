import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import '../../../utils/app_paths.dart';
import '../../../utils/atomic_file_writer.dart';
import '../ai_rules.dart';
import 'record_workflow.dart';
import 'patient_draft_edit.dart';

class AiSessionImage {
  const AiSessionImage({
    required this.id,
    required this.sha256,
    required this.relativePath,
    required this.mimeType,
  });

  final String id;
  final String sha256;
  final String relativePath;
  final String mimeType;

  Map<String, Object?> toJson() => {
    'id': id,
    'sha256': sha256,
    'relativePath': relativePath,
    'mimeType': mimeType,
  };

  static AiSessionImage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final hash = raw['sha256'];
    final relative = raw['relativePath'];
    final mime = raw['mimeType'];
    if (id is! String ||
        hash is! String ||
        relative is! String ||
        mime is! String) {
      return null;
    }
    return AiSessionImage(
      id: id,
      sha256: hash,
      relativePath: relative,
      mimeType: mime,
    );
  }
}

/// 调试用的过程行：思考过程 / 工具调用。界面折叠展示，不回传给模型。
const aiThinkingRole = 'thinking';
const aiToolRole = 'tool';
const aiTraceRoles = {aiThinkingRole, aiToolRole};

/// 结构化查询结果行：text 为 JSON（records / note），界面渲染为卡片。
const aiResultRole = 'result';

/// 用户发送的图片：text 为 JSON（images: [AiSessionImage]），只存本机相对路径。
const aiImagesRole = 'images';

/// 助手处理进度：text 为 JSON（steps: [{label, state}], error）。
const aiProgressRole = 'progress';

/// 不回传给模型、也不算进会话名的界面行。
const aiLocalRoles = {...aiTraceRoles, aiImagesRole, aiProgressRole};

AiChatLine imagesMessage(List<AiSessionImage> images) => AiChatLine(
  aiImagesRole,
  jsonEncode({
    'images': [for (final image in images) image.toJson()],
  }),
);

List<AiSessionImage> imagesOfMessage(AiChatLine line) {
  if (line.role != aiImagesRole) return const [];
  try {
    final decoded = jsonDecode(line.text);
    final raw = decoded is Map ? decoded['images'] : null;
    if (raw is! List) return const [];
    return [
      for (final item in raw) AiSessionImage.fromJson(item),
    ].whereType<AiSessionImage>().toList();
  } on FormatException {
    return const [];
  }
}

enum AiStepState { done, active, error }

class AiProgressStep {
  const AiProgressStep(this.label, this.state);

  final String label;
  final AiStepState state;
}

class AiProgress {
  const AiProgress(this.steps, {this.error});

  final List<AiProgressStep> steps;
  final String? error;

  bool get running => steps.any((s) => s.state == AiStepState.active);

  /// 进入下一步：之前的步骤都标为完成。
  AiProgress advance(String label) => AiProgress([
    for (final step in steps)
      if (step.label != label) AiProgressStep(step.label, AiStepState.done),
    AiProgressStep(label, AiStepState.active),
  ]);

  AiProgress finish() => AiProgress([
    for (final step in steps) AiProgressStep(step.label, AiStepState.done),
  ]);

  AiProgress fail(String message) => AiProgress([
    for (final step in steps)
      AiProgressStep(
        step.label,
        step.state == AiStepState.active ? AiStepState.error : step.state,
      ),
  ], error: message);

  AiChatLine toLine() => AiChatLine(
    aiProgressRole,
    jsonEncode({
      'steps': [
        for (final step in steps)
          {'label': step.label, 'state': step.state.name},
      ],
      'error': error,
    }),
  );

  static AiProgress? of(AiChatLine line) {
    if (line.role != aiProgressRole) return null;
    try {
      final decoded = jsonDecode(line.text);
      if (decoded is! Map) return null;
      final raw = decoded['steps'];
      return AiProgress([
        for (final step in raw is List ? raw : const [])
          if (step is Map && step['label'] is String)
            AiProgressStep(
              step['label'] as String,
              AiStepState.values.firstWhere(
                (s) => s.name == step['state'],
                orElse: () => AiStepState.done,
              ),
            ),
      ], error: decoded['error'] is String ? decoded['error'] as String : null);
    } on FormatException {
      return null;
    }
  }
}

class AiChatLine {
  const AiChatLine(this.role, this.text);

  final String role;
  final String text;

  Map<String, Object?> toJson() => {'role': role, 'text': text};
}

/// 最多保留几次原始模型输出（会话文件里）。
const maxRawResponses = 10;

/// 一次识别请求的模型原始输出（调试查看用）。
class AiRawResponse {
  const AiRawResponse({
    required this.at,
    required this.label,
    required this.imageIds,
    required this.text,
  });

  final DateTime at;

  /// 例如“首次识别”“修订：……”。
  final String label;
  final List<String> imageIds;
  final String text;

  Map<String, Object?> toJson() => {
    'at': at.toIso8601String(),
    'label': label,
    'imageIds': imageIds,
    'text': text,
  };

  static AiRawResponse? fromJson(Object? raw) {
    if (raw is! Map || raw['text'] is! String) return null;
    return AiRawResponse(
      at: DateTime.tryParse(raw['at']?.toString() ?? '') ?? DateTime(1970),
      label: raw['label']?.toString() ?? '识别',
      imageIds: [
        if (raw['imageIds'] is List)
          for (final id in raw['imageIds'] as List) id.toString(),
      ],
      text: raw['text'] as String,
    );
  }
}

class AiSessionDocument {
  AiSessionDocument({
    required this.sessionId,
    required this.accountUserId,
    required this.databaseUuid,
    required this.mode,
    required this.scopes,
    required this.anchorDate,
    this.messages = const [],
    this.images = const [],
    this.rows = const [],
    this.patientEdits = const {},
    this.appointmentEdits = const {},
    this.purchaseDate,
    this.supplier,
    this.startName,
    this.allDates = false,
    this.explicitStart,
    this.explicitEnd,
    this.startImageId,
    this.startRowIndex,
    this.startConfirmedSignature,
    this.selectedPatients = const {},
    this.strikeChoices = const {},
    this.rowDuplicateApprovals = const {},
    this.rowDuplicateSkips = const {},
    this.purchaseSheets = const [],
    this.purchaseChoices = const {},
    this.edits = const [],
    this.draft,
    this.submitting = false,
    this.results = const [],
    this.submittedRecords = const {},
    this.expandedRecords = const {},
    this.collapsedRecords = const {},
    this.rawResponses = const [],
  });

  final String sessionId;
  final int accountUserId;
  final String databaseUuid;
  final AiSessionMode mode;
  final Set<AiScope> scopes;
  DateTime anchorDate;

  /// 会话文件最后保存时间（不序列化，由存储读取文件时填入）。
  DateTime? savedAt;
  List<AiChatLine> messages;
  List<AiSessionImage> images;
  List<PaperRow> rows;
  Map<String, Map<String, Object?>> patientEdits;
  Map<String, PaperRow> appointmentEdits;
  String? purchaseDate;
  String? supplier;
  String? startName;
  bool allDates;
  DateTime? explicitStart;
  DateTime? explicitEnd;
  String? startImageId;
  int? startRowIndex;
  String? startConfirmedSignature;
  Map<String, int> selectedPatients;

  /// 划线拿不准的行：用户选的保留／忽略（imageId#rowIndex → keep／ignore）。
  Map<String, String> strikeChoices;

  /// 整行重复确认按来源行及完整比较签名保存，输入或命中变化后失效。
  Map<String, String> rowDuplicateApprovals;
  Map<String, String> rowDuplicateSkips;

  /// 采购单：每张单头（日期、供应商），按图片。
  List<PurchaseSheet> purchaseSheets;

  /// 采购单：用户的补充与选择（见 purchaseChoiceKey）。
  Map<String, String> purchaseChoices;
  List<String> edits;
  EntryDraft? draft;
  bool submitting;
  List<String> results;

  /// 已逐条录入的记录（按记录标识）。
  Map<String, SubmittedRecord> submittedRecords;

  bool get entryCompleted {
    if (mode == AiSessionMode.query || submitting) return false;
    final heads = draft?.items.where(isRecordHead).toList() ?? [];
    return results.isNotEmpty &&
        heads.isNotEmpty &&
        !heads.any(
          (item) =>
              item.blockReason == '已从本次草稿移除' ||
              item.blockReason == purchaseAllLinesSkippedReason,
        ) &&
        heads.every((item) => item.skipped) &&
        (submittedRecords.isNotEmpty || heads.any(isSubmittedItem));
  }

  /// 手动展开过的已录入记录 / 手动折叠的未录入记录。
  Set<String> expandedRecords;
  Set<String> collapsedRecords;

  /// 调试用：识别／修订时模型返回的原始文本（最近 [maxRawResponses] 次）。
  List<AiRawResponse> rawResponses;

  bool matches(int accountUserId, String databaseUuid) =>
      this.accountUserId == accountUserId && this.databaseUuid == databaseUuid;

  Map<String, Object?> toJson() => {
    'sessionId': sessionId,
    'accountUserId': accountUserId,
    'databaseUuid': databaseUuid,
    'mode': mode.name,
    'scopes': [for (final scope in scopes) scope.name],
    'anchorDate': _day(anchorDate),
    'messages': [for (final line in messages) line.toJson()],
    'images': [for (final image in images) image.toJson()],
    'rows': [for (final row in rows) _rowJson(row)],
    'patientEdits': patientEdits,
    'appointmentEdits': [
      for (final row in appointmentEdits.values) _rowJson(row),
    ],
    'purchaseDate': purchaseDate,
    'supplier': supplier,
    'startName': startName,
    'allDates': allDates,
    'explicitStart': explicitStart == null ? null : _day(explicitStart!),
    'explicitEnd': explicitEnd == null ? null : _day(explicitEnd!),
    'startImageId': startImageId,
    'startRowIndex': startRowIndex,
    'startConfirmedSignature': startConfirmedSignature,
    'selectedPatients': selectedPatients,
    'strikeChoices': strikeChoices,
    'rowDuplicateApprovals': rowDuplicateApprovals,
    'rowDuplicateSkips': rowDuplicateSkips,
    'rawResponses': [for (final raw in rawResponses) raw.toJson()],
    'purchaseSheets': [for (final sheet in purchaseSheets) sheet.toJson()],
    'purchaseChoices': purchaseChoices,
    'edits': edits,
    'draft': draft == null ? null : _draftJson(draft!),
    'submitting': submitting,
    'results': results,
    'submittedRecords': [
      for (final record in submittedRecords.values) record.toJson(),
    ],
    'expandedRecords': expandedRecords.toList(),
    'collapsedRecords': collapsedRecords.toList(),
  };
}

class AiSessionStore {
  Future<Directory> _root(int accountUserId, String databaseUuid) async {
    final app = await AppPaths.appDataPath;
    final directory = Directory(
      path.join(app, 'ai_assistant', '$accountUserId', databaseUuid),
    );
    await directory.create(recursive: true);
    return directory;
  }

  Future<void> save(AiSessionDocument document) async {
    final root = await _root(document.accountUserId, document.databaseUuid);
    final file = File(
      path.join(root.path, 'sessions', '${document.sessionId}.json'),
    );
    await file.parent.create(recursive: true);
    await AtomicFileWriter.write(file, jsonEncode(document.toJson()));
    await AtomicFileWriter.write(
      File(path.join(root.path, 'last_session.txt')),
      document.sessionId,
    );
  }

  Future<AiSessionDocument?> loadLast(
    int accountUserId,
    String databaseUuid,
  ) async {
    final root = await _root(accountUserId, databaseUuid);
    final pointer = File(path.join(root.path, 'last_session.txt'));
    if (!await pointer.exists()) return null;
    final id = (await pointer.readAsString()).trim();
    if (id.isEmpty) return null;
    return load(accountUserId, databaseUuid, id);
  }

  Future<List<AiSessionDocument>> list(
    int accountUserId,
    String databaseUuid,
  ) async {
    final root = await _root(accountUserId, databaseUuid);
    final directory = Directory(path.join(root.path, 'sessions'));
    if (!await directory.exists()) return const [];
    final documents = <AiSessionDocument>[];
    await for (final entity in directory.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      final loaded = _parse(await entity.readAsString());
      if (loaded != null && loaded.matches(accountUserId, databaseUuid)) {
        loaded.savedAt = await entity.lastModified();
        documents.add(loaded);
      }
    }
    documents.sort(
      (a, b) => (b.savedAt ?? DateTime(0)).compareTo(a.savedAt ?? DateTime(0)),
    );
    return documents;
  }

  /// 删除一个会话（含指向它的 last_session 指针和旧版本留下的牙位复核小图）。图片文件按哈希共享，不删除。
  Future<void> delete(
    int accountUserId,
    String databaseUuid,
    String sessionId,
  ) async {
    final root = await _root(accountUserId, databaseUuid);
    final file = File(path.join(root.path, 'sessions', '$sessionId.json'));
    if (await file.exists()) await file.delete();
    // 旧版本的牙位复核小图。
    final crops = Directory(path.join(root.path, 'crops', sessionId));
    if (await crops.exists()) await crops.delete(recursive: true);
    final pointer = File(path.join(root.path, 'last_session.txt'));
    if (await pointer.exists() &&
        (await pointer.readAsString()).trim() == sessionId) {
      await pointer.delete();
    }
  }

  Future<AiSessionDocument?> load(
    int accountUserId,
    String databaseUuid,
    String sessionId,
  ) async {
    final root = await _root(accountUserId, databaseUuid);
    final file = File(path.join(root.path, 'sessions', '$sessionId.json'));
    if (!await file.exists()) return null;
    final loaded = _parse(await file.readAsString());
    if (loaded == null || !loaded.matches(accountUserId, databaseUuid)) {
      return null;
    }
    return loaded;
  }

  Future<AiSessionImage> addImage({
    required AiSessionDocument document,
    required String name,
    required String mimeType,
    required List<int> bytes,
  }) async {
    final root = await _root(document.accountUserId, document.databaseUuid);
    final hash = sha256.convert(bytes).toString();
    final extension = mimeType == 'image/png' ? 'png' : 'jpg';
    final relative = path.join('images', '$hash.$extension');
    final target = File(path.join(root.path, relative));
    await _writeBytes(target, bytes);
    return AiSessionImage(
      id: 'img-${document.images.length + 1}',
      sha256: hash,
      relativePath: relative,
      mimeType: mimeType,
    );
  }

  /// 图片在本机的绝对路径（文件可能已被清理，调用方需处理不存在的情况）。
  Future<String> imagePath(
    AiSessionDocument document,
    AiSessionImage image,
  ) async {
    final root = await _root(document.accountUserId, document.databaseUuid);
    return path.join(root.path, image.relativePath);
  }

  Future<List<int>> readImage(
    AiSessionDocument document,
    AiSessionImage image,
  ) async {
    final root = await _root(document.accountUserId, document.databaseUuid);
    final file = File(path.join(root.path, image.relativePath));
    return file.readAsBytes();
  }

  /// 本机已有提交结果的图片哈希（一批图片只读一次会话列表）。
  Future<Set<String>> submittedHashes(
    int accountUserId,
    String databaseUuid,
  ) async {
    final documents = await list(accountUserId, databaseUuid);
    return {
      for (final document in documents)
        if (document.results.isNotEmpty)
          for (final image in document.images) image.sha256,
    };
  }

  Future<bool> hashWasSubmitted(
    int accountUserId,
    String databaseUuid,
    String hash,
  ) async {
    final documents = await list(accountUserId, databaseUuid);
    for (final document in documents) {
      final hasImage = document.images.any((image) => image.sha256 == hash);
      if (hasImage && document.results.isNotEmpty) return true;
    }
    return false;
  }
}

Future<void> _writeBytes(File target, List<int> bytes) async {
  await target.parent.create(recursive: true);
  final temporary = File('${target.path}${AtomicFileWriter.temporarySuffix}');
  await temporary.writeAsBytes(bytes, flush: true);
  if (await target.exists()) {
    await target.delete();
  }
  await temporary.rename(target.path);
}

/// 解析会话文件（与读取会话同一路径，供测试验证恢复）。
AiSessionDocument? parseAiSession(String raw) => _parse(raw);

AiSessionDocument? _parse(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return null;
  final id = decoded['sessionId'];
  final account = decoded['accountUserId'];
  final databaseUuid = decoded['databaseUuid'];
  final mode = _mode(decoded['mode']);
  final anchor = parseDateOnly(decoded['anchorDate']?.toString());
  if (id is! String ||
      account is! int ||
      databaseUuid is! String ||
      mode == null ||
      anchor == null) {
    return null;
  }
  final scopes = <AiScope>{};
  final rawScopes = decoded['scopes'];
  if (rawScopes is List) {
    for (final scope in rawScopes) {
      final parsed = _scope(scope);
      if (parsed != null) scopes.add(parsed);
    }
  }
  return AiSessionDocument(
    sessionId: id,
    accountUserId: account,
    databaseUuid: databaseUuid,
    mode: mode,
    scopes: scopes,
    anchorDate: anchor,
    messages: _messages(decoded['messages']),
    images: _images(decoded['images']),
    rows: _rows(decoded['rows']),
    appointmentEdits: {
      for (final row in _rows(decoded['appointmentEdits']))
        '${row.imageId}#${row.rowIndex}': row,
    },
    patientEdits: parsePatientEdits(decoded['patientEdits']),
    purchaseDate: _string(decoded['purchaseDate']),
    supplier: _string(decoded['supplier']),
    startName: _string(decoded['startName']),
    allDates: decoded['allDates'] == true,
    explicitStart: parseDateOnly(decoded['explicitStart']?.toString()),
    explicitEnd: parseDateOnly(decoded['explicitEnd']?.toString()),
    startImageId: _string(decoded['startImageId']),
    startConfirmedSignature: _string(decoded['startConfirmedSignature']),
    startRowIndex:
        decoded['startRowIndex'] is int
            ? decoded['startRowIndex'] as int
            : null,
    selectedPatients: _intMap(decoded['selectedPatients']),
    rowDuplicateApprovals: {
      if (decoded['rowDuplicateApprovals'] is Map)
        for (final e in (decoded['rowDuplicateApprovals'] as Map).entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
    },
    rowDuplicateSkips: {
      if (decoded['rowDuplicateSkips'] is Map)
        for (final e in (decoded['rowDuplicateSkips'] as Map).entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
    },
    purchaseSheets: [
      if (decoded['purchaseSheets'] is List)
        for (final raw in decoded['purchaseSheets'] as List)
          if (PurchaseSheet.fromJson(raw) != null) PurchaseSheet.fromJson(raw)!,
    ],
    purchaseChoices: {
      if (decoded['purchaseChoices'] is Map)
        for (final entry in (decoded['purchaseChoices'] as Map).entries)
          if (entry.value is String)
            entry.key.toString(): entry.value as String,
    },
    strikeChoices: {
      if (decoded['strikeChoices'] is Map)
        for (final e in (decoded['strikeChoices'] as Map).entries)
          if (e.value == 'keep' || e.value == 'ignore' || e.value == 'merge')
            e.key.toString(): e.value as String,
    },
    edits: [
      for (final edit
          in decoded['edits'] is List ? decoded['edits'] as List : const [])
        if (edit is String) edit,
    ],
    draft: _draft(decoded['draft']),
    rawResponses: [
      if (decoded['rawResponses'] is List)
        for (final raw in decoded['rawResponses'] as List)
          if (AiRawResponse.fromJson(raw) != null) AiRawResponse.fromJson(raw)!,
    ],
    submitting: decoded['submitting'] == true,
    results: [
      for (final line
          in decoded['results'] is List ? decoded['results'] as List : const [])
        if (line is String) line,
    ],
    submittedRecords: {
      for (final record
          in decoded['submittedRecords'] is List
              ? decoded['submittedRecords'] as List
              : const [])
        if (SubmittedRecord.fromJson(record) case final parsed?)
          parsed.key: parsed,
    },
    expandedRecords: _stringSet(decoded['expandedRecords']),
    collapsedRecords: _stringSet(decoded['collapsedRecords']),
  );
}

Set<String> _stringSet(Object? raw) => {
  for (final v in raw is List ? raw : const [])
    if (v is String) v,
};

List<AiChatLine> _messages(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final line in raw)
      if (line is Map && line['role'] is String && line['text'] is String)
        AiChatLine(line['role'] as String, line['text'] as String),
  ];
}

List<AiSessionImage> _images(Object? raw) {
  if (raw is! List) return const [];
  final images = <AiSessionImage>[];
  for (final image in raw) {
    final parsed = AiSessionImage.fromJson(image);
    if (parsed != null) images.add(parsed);
  }
  return images;
}

List<PaperRow> _rows(Object? raw) {
  if (raw is! List) return const [];
  final rows = <PaperRow>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final imageId = item['imageId'];
    final rowIndex = item['rowIndex'];
    if (imageId is! String || rowIndex is! int) continue;
    rows.add(
      PaperRow(
        imageId: imageId,
        rowIndex: rowIndex,
        rawText: item['rawText']?.toString() ?? '',
        name: _string(item['name']),
        recordNumber: _string(item['recordNumber']),
        gender: _string(item['gender']),
        ageText: _string(item['ageText']),
        address: _string(item['address']),
        phone: _string(item['phone']),
        visitDate: _string(item['visitDate']),
        chargeDate: _string(item['chargeDate']),
        tooth: _tooth(item['tooth']),
        visitItem: _string(item['visitItem']),
        receivableText: _string(item['receivableText']),
        receivedText: _string(item['receivedText']),
        chargeItem: _string(item['chargeItem']),
        paymentMethod: _string(item['paymentMethod']),
        appointmentDate: _string(item['appointmentDate']),
        appointmentItem: _string(item['appointmentItem']),
        materialName: _string(item['materialName']),
        specification: _string(item['specification']),
        quantityText: _string(item['quantityText']),
        unit: _string(item['unit']),
        unitPriceText: _string(item['unitPriceText']),
        continuesPrevious: item['continuesPrevious'] == true,
        uncertainFields: [
          for (final field
              in item['uncertainFields'] is List
                  ? item['uncertainFields'] as List
                  : const [])
            if (field is String) field,
        ],
        voided: item['voided'] == true,
        strikeUncertain: item['strikeUncertain'] == true,
        strikeNote: _string(item['strikeNote']),
        materialType: _string(item['materialType']),
      ),
    );
  }
  return rows;
}

EntryDraft? _draft(Object? raw) {
  if (raw is! Map) return null;
  final mode = _mode(raw['mode']);
  final version = raw['version'];
  final items = raw['items'];
  if (mode == null || version is! int || items is! List) return null;
  final scopes = <AiScope>{};
  final rawScopes = raw['scopes'];
  if (rawScopes is List) {
    for (final scope in rawScopes) {
      final parsed = _scope(scope);
      if (parsed != null) scopes.add(parsed);
    }
  }
  final draft = EntryDraft(
    version: version,
    mode: mode,
    scopes: scopes,
    items:
        [
          for (final item in items)
            if (item is Map) _item(item),
        ].whereType<DraftItem>().toList(),
    displayed: raw['displayed'] == true,
    rangeLabel: raw['rangeLabel']?.toString() ?? '',
  );
  return draft;
}

DraftItem? _item(Map<dynamic, dynamic> raw) {
  final id = raw['id'];
  final label = raw['label'];
  final kind = raw['kind'];
  final action = _action(raw['action']);
  if (id is! String || label is! String || kind is! String || action == null) {
    return null;
  }
  final fields = raw['fields'];
  final item = DraftItem(
    id: id,
    label: label,
    kind: kind,
    action: action,
    source: raw['source']?.toString() ?? '',
    fields:
        fields is Map
            ? fields.map((key, value) => MapEntry(key.toString(), value))
            : <String, Object?>{},
    groupKey: _string(raw['groupKey']),
    linkId: _string(raw['linkId']),
    blockReason: _string(raw['blockReason']),
    baseRevision:
        raw['baseRevision'] is int ? raw['baseRevision'] as int : null,
    operationId: _string(raw['operationId']),
  );
  item.skipped = raw['skipped'] == true;
  return item;
}

Map<String, Object?> _draftJson(EntryDraft draft) => {
  'version': draft.version,
  'mode': draft.mode.name,
  'scopes': [for (final scope in draft.scopes) scope.name],
  'displayed': draft.displayed,
  'rangeLabel': draft.rangeLabel,
  'items': [
    for (final item in draft.items)
      {
        'id': item.id,
        'label': item.label,
        'kind': item.kind,
        'action': item.action.name,
        'source': item.source,
        'fields': item.fields,
        'groupKey': item.groupKey,
        'linkId': item.linkId,
        'blockReason': item.blockReason,
        'baseRevision': item.baseRevision,
        'operationId': item.operationId,
        'skipped': item.skipped,
      },
  ],
};

Map<String, Object?> _rowJson(PaperRow row) => {
  'recordNumber': row.recordNumber,
  'imageId': row.imageId,
  'rowIndex': row.rowIndex,
  'rawText': row.rawText,
  'name': row.name,
  'gender': row.gender,
  'ageText': row.ageText,
  'address': row.address,
  'phone': row.phone,
  'visitDate': row.visitDate,
  'tooth': row.tooth == null ? null : paperToothJson(row.tooth!),
  'visitItem': row.visitItem,
  'receivableText': row.receivableText,
  'receivedText': row.receivedText,
  'chargeItem': row.chargeItem,
  'paymentMethod': row.paymentMethod,
  'appointmentDate': row.appointmentDate,
  'appointmentItem': row.appointmentItem,
  'materialName': row.materialName,
  'specification': row.specification,
  'quantityText': row.quantityText,
  'unit': row.unit,
  'unitPriceText': row.unitPriceText,
  'continuesPrevious': row.continuesPrevious,
  'uncertainFields': row.uncertainFields,
  'voided': row.voided,
  'strikeUncertain': row.strikeUncertain,
  'strikeNote': row.strikeNote,
  'materialType': row.materialType,
};

ToothCross? _tooth(Object? raw) {
  if (raw is! Map) return null;
  return ToothCross(
    topLeft: raw['topLeft']?.toString() ?? '',
    topRight: raw['topRight']?.toString() ?? '',
    bottomLeft: raw['bottomLeft']?.toString() ?? '',
    bottomRight: raw['bottomRight']?.toString() ?? '',
    note: raw['note']?.toString() ?? '',
    uncertain: raw['uncertain'] == true,
    // 旧会话里的 bbox、cropPath、suspect 等复核字段直接忽略。
    checkReason: _string(raw['checkReason']),
  );
}

Map<String, int> _intMap(Object? raw) {
  if (raw is! Map) return {};
  final result = <String, int>{};
  raw.forEach((key, value) {
    if (key is String && value is int) result[key] = value;
  });
  return result;
}

String? _string(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

AiSessionMode? _mode(Object? value) {
  for (final mode in AiSessionMode.values) {
    if (mode.name == value) return mode;
  }
  return null;
}

AiScope? _scope(Object? value) {
  for (final scope in AiScope.values) {
    if (scope.name == value) return scope;
  }
  return null;
}

DraftAction? _action(Object? value) {
  for (final action in DraftAction.values) {
    if (action.name == value) return action;
  }
  return null;
}

String _day(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
