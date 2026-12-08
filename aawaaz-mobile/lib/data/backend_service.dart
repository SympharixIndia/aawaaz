import 'dart:convert';
import 'dart:typed_data';

import '../models/category.dart';
import '../models/query.dart';
import '../models/api/api_parse.dart';
import '../models/api/category_dto.dart';
import '../models/api/request_dto.dart';
import '../models/api/user_dto.dart';
import 'api_client.dart';

/// Typed access to the Aawaaz backend. Methods return DTOs or throw [ApiException].
/// Grows one endpoint per build step (F2+).
class BackendService {
  final ApiClient _api;
  BackendService([ApiClient? api]) : _api = api ?? ApiClient();

  /// Logs in a manager or worker by password. Throws [ApiException] (401 on bad credentials).
  Future<UserDto> login(String username, String password) async {
    final json = await _api.post('/api/auth/login', {
      'username': username,
      'password': password,
    });
    return UserDto.fromJson(json as Map<String, dynamic>);
  }

  /// Logs in a worker by face (1:N). Throws [ApiException] (401 no match / 400 bad photo).
  Future<UserDto> faceLogin(String photoBase64) async {
    final json = await _api.post('/api/auth/face', {'photoBase64': photoBase64});
    return UserDto.fromJson(json as Map<String, dynamic>);
  }

  /// Registers a worker (optionally enrolling a face). 409 if the username is taken.
  Future<UserDto> registerWorker({
    required String username,
    required String name,
    required String password,
    String? profession,
    required String languageCode,
    required String phoneCountryCode,
    required String phoneNumber,
    String? photoBase64,
  }) async {
    final json = await _api.post('/api/workers', {
      'username': username,
      'name': name,
      'password': password,
      'profession': profession,
      'languageCode': languageCode,
      'phoneCountryCode': phoneCountryCode,
      'phoneNumber': phoneNumber,
      'photoBase64': photoBase64,
    });
    return UserDto.fromJson(json as Map<String, dynamic>);
  }

  /// All active workers, for the manager's worker list.
  Future<List<UserDto>> listWorkers() async {
    final json = await _api.get('/api/workers');
    return (json as List)
        .map((e) => UserDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Updates a worker's details (only non-null fields change). 409 if the username is taken.
  Future<UserDto> updateWorker(
    int id, {
    String? name,
    String? profession,
    String? languageCode,
    String? phoneCountryCode,
    String? phoneNumber,
    String? username,
    String? password,
    String? photoBase64,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (profession != null) body['profession'] = profession;
    if (languageCode != null) body['languageCode'] = languageCode;
    if (phoneCountryCode != null) body['phoneCountryCode'] = phoneCountryCode;
    if (phoneNumber != null) body['phoneNumber'] = phoneNumber;
    if (username != null) body['username'] = username;
    if (password != null) body['password'] = password;
    if (photoBase64 != null) body['photoBase64'] = photoBase64;
    final json = await _api.patch('/api/workers/$id', body);
    return UserDto.fromJson(json as Map<String, dynamic>);
  }

  /// Deactivates a worker (soft-delete: they can no longer log in; history is kept).
  Future<void> deleteWorker(int id) async {
    await _api.delete('/api/workers/$id');
  }

  /// Parses a manager's spoken disposition (English) into a reply comment + the status they
  /// indicated (null = none spoken → keep the current status).
  Future<({QueryStatus? status, String comment})> parseDisposition(String text) async {
    final json = await _api.post(
        '/api/disposition', {'text': text, 'language': 'en-IN'});
    final m = json as Map<String, dynamic>;
    final s = m['status'] as String?;
    return (
      status: (s == null || s == 'NONE') ? null : ApiParse.status(s),
      comment: (m['comment'] as String?)?.trim() ?? '',
    );
  }

  /// Downloads the manager Excel export (.xlsx bytes). Optional from/to date range
  /// (inclusive); omitted → all tickets. The active-worker roster is always included.
  Future<Uint8List> exportRequestsXlsx({DateTime? from, DateTime? to}) async {
    final q = <String, dynamic>{};
    if (from != null) q['from'] = _ymd(from);
    if (to != null) q['to'] = _ymd(to);
    return _api.getBytes('/api/export/requests.xlsx', query: q);
  }

  /// Fire-and-forget conversation trace for live backend-terminal debugging.
  /// Never throws — debugging must not affect the flow.
  Future<void> logEvent(String role, String message) async {
    try {
      await _api.post('/api/debug/event', {'role': role, 'message': message});
    } catch (_) {
      // ignore — purely a debug aid
    }
  }

  /// Text-to-speech (Sarvam, via the backend). Returns base64 WAV audio. Throws
  /// [ApiException] 503 when TTS isn't configured/available → caller uses device TTS.
  Future<String> synthesize(String text, String languageCode) async {
    final json = await _api.post('/api/tts', {
      'text': text,
      'languageCode': languageCode,
    });
    return ((json as Map<String, dynamic>)['audioBase64'] ?? '').toString();
  }

  /// Cloud speech-to-text (Sarvam, via the backend). Returns the transcript
  /// (possibly empty). Throws [ApiException] 503 when STT isn't configured/available
  /// so the caller can fall back to on-device recognition.
  Future<String> transcribe(List<int> audioBytes, String languageCode) async {
    final json = await _api.post('/api/stt', {
      'audioBase64': base64Encode(audioBytes),
      'languageCode': languageCode,
    });
    return ((json as Map<String, dynamic>)['text'] ?? '').toString();
  }

  /// Classifies a worker's spoken utterance (hybrid LLM/rules on the backend).
  /// Returns the intent plus any extracted ticket number / cleaned problem text.
  Future<({String intent, int? ticketNumber, String? requestText, String? category})>
      classifyIntent(
    String text,
    String languageCode,
  ) async {
    final json = await _api.post('/api/intent', {
      'text': text,
      'languageCode': languageCode,
    });
    final m = json as Map<String, dynamic>;
    return (
      intent: (m['intent'] ?? 'UNKNOWN').toString(),
      ticketNumber: (m['ticketNumber'] as num?)?.toInt(),
      requestText: m['requestText'] as String?,
      category: m['category'] as String?,
    );
  }

  /// Files a request. Returns the created request (its `id` is the ticket number).
  Future<RequestDto> createRequest({
    required int workerId,
    required String originalText,
    required String originalLanguage,
    required String categoryKey,
    required Urgency urgency,
  }) async {
    final json = await _api.post('/api/requests', {
      'workerId': workerId,
      'originalText': originalText,
      'originalLanguage': originalLanguage,
      'categoryKey': categoryKey,
      'urgency': ApiParse.urgencyToApi(urgency),
    });
    return RequestDto.fromJson(json as Map<String, dynamic>);
  }

  /// Manager listing: optional day/status/category filters; backend returns it
  /// sorted by category priority then newest first.
  Future<List<RequestDto>> listRequests({
    DateTime? date,
    String? status,
    String? categoryKey,
  }) async {
    final query = <String, dynamic>{};
    if (date != null) query['date'] = _ymd(date);
    if (status != null) query['status'] = status;
    if (categoryKey != null) query['categoryKey'] = categoryKey;
    final json = await _api.get('/api/requests', query: query);
    return (json as List)
        .map((e) => RequestDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// A worker's own requests, newest first.
  Future<List<RequestDto>> requestsForWorker(int workerId) async {
    final json = await _api.get('/api/requests', query: {'workerId': workerId});
    return (json as List)
        .map((e) => RequestDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// One request by ticket number (worker status lookup). 404 if absent.
  Future<RequestDto> requestByTicket(int id) async {
    final json = await _api.get('/api/requests/$id');
    return RequestDto.fromJson(json as Map<String, dynamic>);
  }

  /// Manager update: status and/or comment (comment language defaults server-side).
  Future<RequestDto> updateRequest(
    int id, {
    QueryStatus? status,
    String? managerComment,
  }) async {
    final body = <String, dynamic>{};
    if (status != null) body['status'] = ApiParse.statusToApi(status);
    if (managerComment != null) body['managerComment'] = managerComment;
    final json = await _api.patch('/api/requests/$id', body);
    return RequestDto.fromJson(json as Map<String, dynamic>);
  }

  Future<List<CategoryDto>> listCategories() async {
    final json = await _api.get('/api/categories');
    return (json as List)
        .map((e) => CategoryDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<CategoryDto> setCategoryPriority(String key, int priority) async {
    final json = await _api.put('/api/categories/$key/priority', {'priority': priority});
    return CategoryDto.fromJson(json as Map<String, dynamic>);
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

