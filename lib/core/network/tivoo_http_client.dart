import 'package:http/http.dart' as http;

/// Shared HTTP client, so requests to the backend reuse open connections.
class TivooHttpClient {
  TivooHttpClient._();

  static final http.Client instance = http.Client();
}
