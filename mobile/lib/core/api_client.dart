import 'package:dio/dio.dart';

import 'api_exception.dart';
import 'config.dart';
import 'token_storage.dart';

/// Wraps Dio with:
///  - the platform base URL,
///  - a request interceptor that attaches the stored JWT automatically,
///  - error mapping so every failure surfaces as an [ApiException].
class ApiClient {
  ApiClient(this._tokenStorage) : _dio = Dio() {
    _dio.options
      ..baseUrl = AppConfig.baseUrl
      ..connectTimeout = const Duration(seconds: 10)
      ..receiveTimeout = const Duration(seconds: 15)
      ..contentType = 'application/json';

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await _tokenStorage.read();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
      ),
    );
  }

  final Dio _dio;
  final TokenStorage _tokenStorage;

  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? query}) =>
      _guard(() => _dio.get(path, queryParameters: query));

  /// GET raw binary (e.g. a file download). Returns the response bytes.
  Future<List<int>> getBytes(String path, {Map<String, dynamic>? query}) async {
    final res = await _guard(
      () => _dio.get<List<int>>(
        path,
        queryParameters: query,
        options: Options(responseType: ResponseType.bytes),
      ),
    );
    return (res.data as List<int>?) ?? const <int>[];
  }

  Future<Response<dynamic>> post(
    String path, {
    Object? data,
    Duration? receiveTimeout,
  }) => _guard(
    () => _dio.post(
      path,
      data: data,
      options: receiveTimeout != null
          ? Options(receiveTimeout: receiveTimeout)
          : null,
    ),
  );

  /// Multipart POST (file uploads). Dio sets the multipart boundary from the
  /// [FormData]; we override the default JSON content-type for this request.
  Future<Response<dynamic>> postMultipart(String path, FormData data) => _guard(
    () => _dio.post(
      path,
      data: data,
      options: Options(contentType: Headers.multipartFormDataContentType),
    ),
  );

  Future<Response<dynamic>> patch(String path, {Object? data}) =>
      _guard(() => _dio.patch(path, data: data));

  Future<Response<dynamic>> put(String path, {Object? data}) =>
      _guard(() => _dio.put(path, data: data));

  Future<Response<dynamic>> delete(String path) =>
      _guard(() => _dio.delete(path));

  Future<Response<dynamic>> _guard(
    Future<Response<dynamic>> Function() request,
  ) async {
    try {
      return await request();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}
