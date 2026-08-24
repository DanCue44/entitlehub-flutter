import 'dart:convert';
import 'package:http/http.dart' as http;

import 'models.dart';
import 'version.dart';

/// Minimal typed HTTP layer: bearer auth, the SDK-version header, JSON decode, typed errors.
class EntitleHubHttp {
  final String baseUrl;
  final String apiKey;
  EntitleHubHttp(this.baseUrl, this.apiKey);

  Future<Map<String, dynamic>> get(String path) => _send('GET', path, null);
  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) => _send('POST', path, body);

  Future<Map<String, dynamic>> _send(String method, String path, Map<String, dynamic>? body) async {
    final uri = Uri.parse('$baseUrl$path');
    final headers = <String, String>{
      'Authorization': 'Bearer $apiKey',
      'X-EntitleHub-Client': 'flutter/$entitleHubSdkVersion',
      if (body != null) 'Content-Type': 'application/json',
    };

    http.Response res;
    try {
      res = method == 'POST'
          ? await http.post(uri, headers: headers, body: jsonEncode(body))
          : await http.get(uri, headers: headers);
    } catch (e) {
      throw EntitleHubException(EntitleHubErrorCode.network, e.toString());
    }

    final text = res.body;
    final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final msg = (decoded is Map && decoded['error'] is String)
          ? decoded['error'] as String
          : 'HTTP ${res.statusCode}';
      throw EntitleHubException(EntitleHubErrorCode.api, msg);
    }
    return decoded as Map<String, dynamic>;
  }
}
