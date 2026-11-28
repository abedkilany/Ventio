import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/host/host_credentials.dart';

class _TlsFixture {
  const _TlsFixture({
    required this.directory,
    required this.certificate,
    required this.privateKey,
  });

  final Directory directory;
  final File certificate;
  final File privateKey;
}

Future<String> _findOpenSsl() async {
  final configured = Platform.environment['OPENSSL_BINARY'];
  final programFiles = Platform.environment['ProgramFiles'];
  final candidates = <String>[
    if (configured != null && configured.isNotEmpty) configured,
    'openssl',
    if (Platform.isWindows && programFiles != null)
      '$programFiles\\Git\\usr\\bin\\openssl.exe',
  ];

  for (final candidate in candidates) {
    try {
      final result = await Process.run(candidate, const ['version']);
      if (result.exitCode == 0) return candidate;
    } on ProcessException {
      // Try the next local OpenSSL installation.
    }
  }

  throw StateError(
    'OpenSSL is required for the temporary localhost TLS test fixture. '
    'Set OPENSSL_BINARY to its executable path if it is not on PATH.',
  );
}

Future<_TlsFixture> _createTlsFixture() async {
  final directory = await Directory.systemTemp.createTemp(
    'ventio-tls-loopback-',
  );
  final certificate = File(
    '${directory.path}${Platform.pathSeparator}localhost.cert.pem',
  );
  final privateKey = File(
    '${directory.path}${Platform.pathSeparator}localhost.key.pem',
  );
  try {
    final result = await Process.run(await _findOpenSsl(), [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-sha256',
      '-days',
      '1',
      '-subj',
      '/CN=localhost',
      '-addext',
      'subjectAltName=DNS:localhost',
      '-keyout',
      privateKey.path,
      '-out',
      certificate.path,
    ]);
    if (result.exitCode != 0 ||
        !certificate.existsSync() ||
        !privateKey.existsSync()) {
      throw StateError(
        'OpenSSL could not create the temporary TLS fixture: ${result.stderr}',
      );
    }
    return _TlsFixture(
      directory: directory,
      certificate: certificate,
      privateKey: privateKey,
    );
  } catch (_) {
    await directory.delete(recursive: true);
    rethrow;
  }
}

void main() {
  test(
    'real TLS pin probes reject wrong trust and release both socket halves',
    () async {
      final fixture = await _createTlsFixture();
      SecureServerSocket? server;
      StreamSubscription<SecureSocket>? listener;
      final peers = <SecureSocket>[];
      Process? child;
      try {
        final context = SecurityContext()
          ..useCertificateChain(fixture.certificate.path)
          ..usePrivateKey(fixture.privateKey.path);
        final serverSocket = await SecureServerSocket.bind(
          '127.0.0.1',
          0,
          context,
        );
        server = serverSocket;
        listener = serverSocket.listen((peer) {
          peers.add(peer);
          // Keep the peer's send direction open, like an idle HTTP TLS listener.
          // A probe must release its own receiving handle without waiting for it.
          peer.listen((_) {}, onError: (Object _) {});
        }, onError: (Object _) {});
        final der = base64Decode(
          fixture.certificate.readAsStringSync().replaceAll(
            RegExp(r'-----BEGIN CERTIFICATE-----|-----END CERTIFICATE-----|\s'),
            '',
          ),
        );
        final config = File('.dart_tool/package_config.json').absolute;
        final packages = jsonDecode(config.readAsStringSync()) as Map;
        final flutter = (packages['packages'] as List).cast<Map>().singleWhere(
          (entry) => entry['name'] == 'flutter',
        );
        final root = Uri.directory(
          config.uri.resolve(flutter['rootUri'] as String).toFilePath(),
        );
        final dart = root
            .resolve(
              '../../bin/cache/dart-sdk/bin/${Platform.isWindows ? 'dart.exe' : 'dart'}',
            )
            .toFilePath();
        child = await Process.start(dart, [
          '--packages=${config.path}',
          'test/support/tls_pin_process.dart',
          '${serverSocket.port}',
          HostCredentialVault.certificateFingerprint(der),
        ]);
        final output = utf8.decoder.bind(child.stdout).join();
        final errors = utf8.decoder.bind(child.stderr).join();
        expect(await child.exitCode.timeout(const Duration(seconds: 8)), 0);
        expect(await output, contains('TLS_PIN_AND_HOSTNAME_VALIDATED'));
        expect(await errors, isEmpty);
      } finally {
        child?.kill();
        for (final peer in peers) {
          peer.destroy();
        }
        if (listener != null) await listener.cancel();
        if (server != null) await server.close();
        await fixture.directory.delete(recursive: true);
      }
    },
  );
}
