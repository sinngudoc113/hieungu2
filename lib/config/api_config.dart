import 'package:flutter/foundation.dart';

String apiBaseUrl() {
  const configuredUrl = String.fromEnvironment('API_BASE_URL');
  if (configuredUrl.isNotEmpty) {
    return configuredUrl;
  }

  if (kIsWeb) {
    return 'http://localhost:3000';
  }

  return 'http://10.0.2.2:3000';
}
