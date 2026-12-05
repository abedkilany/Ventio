import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Opt in only from non-widget suites that bind a real IPv4 loopback server.
///
/// The shared Flutter test config initializes the widget binding, which
/// otherwise replaces all HTTP clients with a fake 400 response.
void useRealLoopbackHttpForSuite() {
  HttpOverrides? previous;
  setUpAll(() {
    previous = HttpOverrides.current;
    HttpOverrides.global = _LoopbackHttpOverrides();
  });
  tearDownAll(() {
    HttpOverrides.global = previous;
  });
}

class _LoopbackHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (uri, proxyHost, proxyPort) async {
      if (uri.host != '127.0.0.1' || proxyHost != null || proxyPort != null) {
        throw StateError(
          'Only direct IPv4 loopback test connections are allowed.',
        );
      }
      return Socket.startConnect(InternetAddress.loopbackIPv4, uri.port);
    };
    return client;
  }
}
