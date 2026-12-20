import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../ecosystem/data/ecosystem_api_failure.dart';
import '../../ecosystem/domain/ecosystem_repository.dart';

typedef WorkspaceRow = Map<String, Object?>;

class WorkspaceFailure implements Exception {
  const WorkspaceFailure(this.message);
  final String message;
}

class WorkspaceApi {
  const WorkspaceApi(this._dio, this._token);

  final Dio _dio;
  final String _token;

  String get apiBaseUrl => _dio.options.baseUrl;

  Future<List<WorkspaceRow>> list(
    String path, {
    Map<String, Object?>? query,
  }) async {
    final body = await _request(path, query: query);
    if (body is List<Object?> && body.every((row) => row is WorkspaceRow)) {
      return body.cast<WorkspaceRow>();
    }
    throw const WorkspaceFailure('The server returned an unexpected list.');
  }

  Future<List<WorkspaceRow>> listOptional(String path) async {
    try {
      return await list(path);
    } on _WorkspaceNotFound {
      return const [];
    }
  }

  Future<WorkspaceRow?> read(String path) async {
    final body = await _request(path);
    if (body == null || body is WorkspaceRow) return body as WorkspaceRow?;
    throw const WorkspaceFailure('The server returned an unexpected response.');
  }

  Future<WorkspaceRow?> readOptional(String path) async {
    try {
      return await read(path);
    } on _WorkspaceNotFound {
      return null;
    }
  }

  Future<WorkspaceRow?> write(
    String path, {
    String method = 'POST',
    Object? data,
  }) async {
    final body = await _request(path, method: method, data: data);
    return body is WorkspaceRow ? body : null;
  }

  Future<void> decideNegotiation(
    String id, {
    required bool accept,
    String? paymentMethod,
  }) async {
    await _request(
      'price_negotiation/${Uri.encodeComponent(id)}',
      method: 'PATCH',
      data: {
        'status': accept ? 'accepted' : 'rejected',
        'payment_method': ?paymentMethod,
      },
      mapFailure: offerDecisionFailure,
    );
  }

  FormData form(Map<String, String> values) => FormData.fromMap(values);

  Future<Uint8List> downloadBytes(String path) async {
    final body = await _request(path, responseType: ResponseType.bytes);
    if (body is Uint8List) return body;
    if (body is List<int>) return Uint8List.fromList(body);
    throw const WorkspaceFailure('Could not download the file.');
  }

  Future<void> upload(
    String path, {
    String method = 'POST',
    required String fileField,
    required String filename,
    required int length,
    required Stream<List<int>> Function() openRead,
    DioMediaType? contentType,
    Map<String, String> fields = const {},
    ProgressCallback? onSendProgress,
  }) async {
    await _request(
      path,
      method: method,
      onSendProgress: onSendProgress,
      data: FormData.fromMap({
        ...fields,
        fileField: MultipartFile.fromStream(
          openRead,
          length,
          filename: filename,
          contentType: contentType,
        ),
      }),
    );
  }

  Future<Object?> _request(
    String path, {
    String method = 'GET',
    Object? data,
    Map<String, Object?>? query,
    ResponseType? responseType,
    EcosystemFailure Function(DioException)? mapFailure,
    ProgressCallback? onSendProgress,
  }) async {
    if (_dio.options.baseUrl.isEmpty || _token.isEmpty) {
      throw const WorkspaceFailure(
        'This feature is unavailable on this build.',
      );
    }
    try {
      final response = await _dio.request<Object?>(
        path,
        data: data,
        queryParameters: query,
        onSendProgress: onSendProgress,
        options: Options(
          method: method,
          responseType: responseType,
          headers: {'Authorization': 'Bearer $_token'},
        ),
      );
      return response.data;
    } on DioException catch (error) {
      if (mapFailure != null) throw mapFailure(error);
      throw switch (error.response?.statusCode) {
        404 => const _WorkspaceNotFound(),
        401 ||
        403 => const WorkspaceFailure('Access denied. Sign in and retry.'),
        409 => const WorkspaceFailure('This item changed. Refresh and retry.'),
        422 => const WorkspaceFailure(
          'The server could not accept these details.',
        ),
        _ => const WorkspaceFailure(
          'Could not complete the request. Try again.',
        ),
      };
    }
  }
}

class _WorkspaceNotFound extends WorkspaceFailure {
  const _WorkspaceNotFound() : super('This item could not be found.');
}
