import 'dart:io';

import 'package:dio/dio.dart';

import '../../data/models/api_profile_model.dart';

/// Creates isolated Dio instances per profile so secrets and custom headers
/// never leak into another provider's request.
class DioClient {
  const DioClient();

  Dio forProfile(
    ApiProviderProfile profile, {
    required String? apiKey,
    Map<String, String> extraHeaders = const {},
  }) {
    final headers = <String, dynamic>{
      'Accept': 'application/json',
      ...profile.customHeaders,
      ...extraHeaders,
    }..removeWhere((key, _) => key.startsWith('X-AI-Pulse-'));
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      switch (profile.providerType) {
        case ProviderType.anthropic:
          headers['x-api-key'] = apiKey.trim();
          headers['anthropic-version'] ??= '2023-06-01';
        case ProviderType.gemini:
          headers['x-goog-api-key'] = apiKey.trim();
        default:
          headers['Authorization'] ??= 'Bearer ${apiKey.trim()}';
      }
    }

    if (profile.rawRequestUrl.contains('{team_id}') && profile.teamId.isEmpty) {
      throw const FormatException(
        'Enter your Team ID (console.x.ai → Settings → Team).',
      );
    }
    final uri = Uri.tryParse(profile.requestUrl);
    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const FormatException(
        'Enter a valid absolute http(s) Base URL and endpoint.',
      );
    }

    return Dio(
      BaseOptions(
        baseUrl: profile.baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 20),
        responseType: ResponseType.json,
        followRedirects: true,
        maxRedirects: 5,
        headers: headers,
        // Error responses often contain useful JSON. Return them to the mapper
        // and let the repository report the HTTP status separately.
        validateStatus: (_) => true,
      ),
    );
  }

  static String readableError(Object error) {
    if (error is DioException) {
      final response = error.response;
      if (response != null) {
        return 'HTTP ${response.statusCode}: ${error.message ?? 'Request failed'}';
      }
      return switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          'The request timed out. Check the endpoint and your connection.',
        DioExceptionType.connectionError =>
          'Cannot reach the host. Check the Base URL and internet connection.',
        _ => error.message ?? 'Network request failed.',
      };
    }
    if (error is SocketException) {
      return 'Network unavailable: ${error.message}';
    }
    if (error is FormatException) return error.message;
    return error.toString().replaceFirst('Exception: ', '');
  }
}
