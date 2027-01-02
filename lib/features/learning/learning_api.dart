import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/neuro_api.dart';

typedef Json = Map<String, dynamic>;
Json objectOf(dynamic value) {
  if (value is! Map) {
    throw const FormatException('Unexpected response from NeuroClass.');
  }
  return Map<String, dynamic>.from(value);
}

List<Json> rowsOf(dynamic value) {
  if (value is! List) {
    throw const FormatException('Unexpected list from NeuroClass.');
  }
  return value.map(objectOf).toList();
}

String labelOf(dynamic v, [String fallback = '']) =>
    v == null || '$v'.trim().isEmpty ? fallback : '$v';
List<String> citationsOf(dynamic raw) {
  if (raw is! List) return raw is String && raw.isNotEmpty ? [raw] : [];
  return raw
      .map(
        (v) => v is Map
            ? labelOf(v['source'] ?? v['name'] ?? v['title'] ?? v['material'])
            : labelOf(v),
      )
      .where((v) => v.isNotEmpty)
      .toSet()
      .toList();
}

const materialMime = <String, String>{
  'pdf': 'application/pdf',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'txt': 'text/plain',
  'md': 'text/markdown',
  'csv': 'text/csv',
  'json': 'application/json',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'zip': 'application/zip',
  'cpp': 'text/plain',
  'c': 'text/plain',
  'py': 'text/plain',
  'java': 'text/plain',
  'js': 'text/javascript',
  'ts': 'text/plain',
  'webp': 'image/webp',
  'ipynb': 'application/x-ipynb+json',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
};

class LocalUpload {
  const LocalUpload(this.name, this.mime, this.bytes);
  final String name, mime;
  final Uint8List bytes;
}

// Material processing is stricter than general assignment attachments.
void checkClassMaterial(LocalUpload upload) {
  final b = upload.bytes;
  final ext = upload.name.split('.').last.toLowerCase();
  if (b.isEmpty || b.length > 15 * 1024 * 1024) {
    throw const FormatException('Choose a non-empty material up to 15 MB.');
  }
  if (upload.mime != materialMime[ext] ||
      !const {'pdf', 'docx', 'txt', 'md', 'csv', 'json'}.contains(ext)) {
    throw const FormatException('The type does not match the file name.');
  }
  if (ext == 'pdf' || ext == 'docx') {
    final signature = ext == 'pdf' ? ascii.encode('%PDF-') : [80, 75, 3, 4];
    if (b.length < signature.length ||
        !signature.asMap().entries.every(
          (entry) => b[entry.key] == entry.value,
        )) {
      throw const FormatException('The file does not match its extension.');
    }
    return;
  }
  if (b.length > 2000000 || b.contains(0)) {
    throw const FormatException('Select a UTF-8 text file up to 2 MB.');
  }
  try {
    final text = utf8.decode(b);
    if (text.trim().isEmpty) throw const FormatException();
    if (ext == 'json') jsonDecode(text);
  } on FormatException {
    throw const FormatException('Check text encoding and file contents.');
  }
}

Future<LocalUpload?> pickLearningFile(
  List<String> extensions,
  int maxBytes,
) async {
  final supported = extensions
      .map((e) => e.toLowerCase().replaceFirst(RegExp(r'^\.'), ''))
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList();
  if (supported.isEmpty) {
    throw const FormatException(
      'No file types are enabled for this assignment.',
    );
  }
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: supported,
  );
  if (file == null) return null;
  final length = file.lengthSync() ?? await file.length();
  if (length != null && (length <= 0 || length > maxBytes)) {
    throw FormatException(
      'Choose a non-empty file no larger than ${maxBytes ~/ 1048576} MB.',
    );
  }
  final ext = file.name.split('.').last.toLowerCase();
  if (!supported.contains(ext)) {
    throw const FormatException('That file type is not allowed.');
  }
  final sink = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    if (sink.length + chunk.length > maxBytes) {
      throw const FormatException('The selected file exceeds the size limit.');
    }
    sink.add(chunk);
  }
  if (sink.isEmpty) throw const FormatException('This file is empty.');
  return LocalUpload(
    file.name,
    materialMime[ext] ?? 'application/octet-stream',
    sink.takeBytes(),
  );
}

Future<void> openSignedFile(Json payload) async {
  final u = Uri.tryParse(labelOf(payload['url']));
  if (u == null ||
      u.scheme != 'https' ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty) {
    throw const FormatException('A secure download link was not available.');
  }
  if (!await launchUrl(u, mode: LaunchMode.externalApplication)) {
    throw const FormatException('Your device could not open this file.');
  }
}

class LearningApi {
  LearningApi(this.api, this.classroomId);
  final NeuroApi api;
  final String classroomId;
  String get classroom =>
      '/api/v1/classrooms/${Uri.encodeComponent(classroomId)}';
  String assignment(String id) =>
      '/api/v1/assignments/${Uri.encodeComponent(id)}';
  Future<List<Json>> materials() async => rowsOf(
    objectOf(
      await api.get('/api/materials', query: {'classroomId': classroomId}),
    )['materials'],
  );
  Future<Json> uploadMaterial(LocalUpload f) async {
    checkClassMaterial(f);
    return objectOf(
      await api.multipart(
        '/api/materials',
        fields: {'classroomId': classroomId},
        bytes: f.bytes,
        filename: f.name,
        mimeType: f.mime,
      ),
    );
  }

  Future<Json> materialLink(String id) async => objectOf(
    await api.get(
      '/api/materials/download',
      query: {'classroomId': classroomId, 'materialId': id},
    ),
  );
  Future<List<Json>> assignments() async =>
      rowsOf(objectOf(await api.get('$classroom/assignments'))['assignments']);
  Future<Json> detail(String id) async =>
      objectOf(await api.get(assignment(id)));
  Future<Json> create(Json body) async =>
      objectOf(await api.post('$classroom/assignments', body: body));
  Future<Json> edit(String id, Json body) async =>
      objectOf(await api.patch(assignment(id), body: body));
  Future<void> status(String id, String action) async {
    if (!const {
      'publish',
      'unpublish',
      'close',
      'reopen',
      'archive',
    }.contains(action)) {
      throw ArgumentError('Unknown action');
    }
    await api.post('${assignment(id)}/$action', body: {});
  }

  Future<void> deleteDraft(String id) async {
    await api.delete(assignment(id));
  }

  Future<Json?> mySubmission(String id) async {
    final res = objectOf(await api.get('${assignment(id)}/my-submission'));
    return res['submission'] == null ? null : objectOf(res['submission']);
  }

  Future<void> saveDraft(String id, Json patch) async {
    final ack = objectOf(
      await api.put('${assignment(id)}/my-submission', body: patch),
    );
    if (ack['savedAt'] == null || ack['workingCopyOnly'] == true) {
      throw const FormatException(
        'Cloud draft not confirmed. Reload the assignment before submitting.',
      );
    }
  }

  Future<Json> submit(String id) async {
    final res = objectOf(
      await api.post('${assignment(id)}/my-submission/submit', body: {}),
    );
    final sub = objectOf(res['submission']);
    if (!const {
      'submitted',
      'late',
      'evaluated',
      'returned',
    }.contains(sub['status'])) {
      throw const FormatException('Submission has not been confirmed.');
    }
    return sub;
  }

  Future<void> addFile(
    String id,
    LocalUpload f, {
    required bool teacher,
  }) async {
    await api.multipart(
      '${assignment(id)}/${teacher ? 'attachments' : 'my-submission/files'}',
      bytes: f.bytes,
      filename: f.name,
      mimeType: f.mime,
    );
  }

  Future<Json> runCode(
    String id,
    String language,
    String source, {
    required bool samples,
    String stdin = '',
  }) async {
    final result = objectOf(
      await api.post(
        '/api/v1/code/run',
        body: {
          'contextType': 'assignment',
          'contextId': id,
          'language': language,
          'source': source,
          'mode': samples ? 'samples' : 'custom',
          if (!samples) 'stdin': stdin,
        },
      ),
    );
    if (samples ? result['results'] is! List : result['run'] is! Map) {
      throw const FormatException('No runner output was confirmed.');
    }
    return result;
  }

  Future<List<Json>> roster(String id) async => rowsOf(
    objectOf(await api.get('${assignment(id)}/submissions'))['students'],
  );
  Future<Json> review(String id) async =>
      objectOf(await api.get('/api/v1/submissions/${Uri.encodeComponent(id)}'));
  Future<Json> grade(
    String id,
    num score,
    String feedback,
    bool release,
  ) async => objectOf(
    await api.post(
      '/api/v1/submissions/${Uri.encodeComponent(id)}/grade',
      body: {'score': score, 'feedback': feedback, 'returnToStudent': release},
    ),
  );
  Future<List<Json>> threads() async {
    final user = api.client.auth.currentUser;
    if (user == null) throw StateError('Please sign in again.');
    return rowsOf(
      await api.client
          .from('learning_threads')
          .select('id,title,created_at')
          .eq('classroom_id', classroomId)
          .eq('student_user_id', user.id)
          .order('created_at', ascending: false)
          .limit(30),
    );
  }

  Future<List<Json>> messages(String tid) async => rowsOf(
    await api.client
        .from('learning_messages')
        .select('id,role,content,citations,confidence,answer_state,created_at')
        .eq('thread_id', tid)
        .order('created_at', ascending: false)
        .limit(100),
  ).reversed.toList();
  Future<Json> ask(String question, String? tid) async {
    final res = objectOf(
      await api.post(
        '/api/ai/classroom-answer',
        body: {
          'classroomId': classroomId,
          'question': question,
          'threadId': ?tid,
        },
      ),
    );
    if (res['success'] != true ||
        res['threadId'] == null ||
        labelOf(objectOf(res['answer'])['answer']).isEmpty) {
      throw const FormatException('No tutor answer was confirmed.');
    }
    return res;
  }
}
