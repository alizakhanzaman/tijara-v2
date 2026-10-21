import 'package:dio/dio.dart';

/// A user-facing error. `message` is safe to show directly in the UI — it maps
/// the backend's known status codes and error shapes to readable text rather
/// than dumping raw JSON.
class ApiException implements Exception {
  ApiException({required this.message, this.statusCode});

  final String message;
  final int? statusCode;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;

  factory ApiException.fromDio(DioException e) {
    // No HTTP response at all -> connectivity/timeout.
    if (e.response == null) {
      return ApiException(
        message:
            'Cannot reach the server. Make sure the backend is running and the '
            'base URL is correct for your device (see AppConfig).',
      );
    }

    final status = e.response!.statusCode;
    final serverMessage = _extractServerMessage(e.response!.data);

    // Prefer the backend's own message when it sent one (e.g. "Invalid email or
    // password", "This account is awaiting administrator approval").
    if (serverMessage != null && serverMessage.isNotEmpty) {
      return ApiException(message: serverMessage, statusCode: status);
    }

    // Fallbacks per known status code.
    final fallback = switch (status) {
      400 => 'Please check the details you entered and try again.',
      401 => 'Your session has expired. Please log in again.',
      403 => 'You don\'t have permission to do that.',
      404 => 'We couldn\'t find what you were looking for.',
      409 => 'That conflicts with something that already exists.',
      _ =>
        'Something went wrong (code ${status ?? 'unknown'}). Please try again.',
    };
    return ApiException(message: fallback, statusCode: status);
  }

  /// Understands the two backend error shapes:
  ///   { "error": "message" }                                  (AppError / notFound)
  ///   { "error": "ValidationError", "message": "...",
  ///     "details": [ { "path": "...", "message": "..." } ] }  (Zod)
  static String? _extractServerMessage(dynamic data) {
    if (data is! Map) return null;

    if (data['error'] == 'ValidationError') {
      final details = data['details'];
      if (details is List && details.isNotEmpty) {
        final msgs = details
            .map((d) => (d is Map ? d['message'] : null)?.toString())
            .where((m) => m != null && m.isNotEmpty)
            .toList();
        if (msgs.isNotEmpty) return msgs.join('\n');
      }
      return data['message']?.toString();
    }

    if (data['error'] is String) return data['error'] as String;
    if (data['message'] is String) return data['message'] as String;
    return null;
  }
}
