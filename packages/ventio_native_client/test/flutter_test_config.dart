import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

// Bound stalled automated widget tests without skipping or weakening assertions.
// Real-device integration tests live outside this directory. A legitimately
// slow widget test may declare an explicit, reviewed timeout of its own.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  if (binding is AutomatedTestWidgetsFlutterBinding) {
    binding.defaultTestTimeout = const Timeout(Duration(seconds: 60));
  }
  await testMain();
}
