# D016-R1 targeted run logs

## Lane A profile-on

```text
00:00 +0: loading /workspace/work/ventio-r1-lane-a/packages/ventio_native_client/test/records/s101_query_global_search_benchmark_test.dart
00:00 +0: (setUpAll)
00:00 +0: S101-A profile authorized SQLite query and global search paths

```

## Lane B first compile attempt (before nullable-cascade fix)

```text
00:00 +0: loading /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart
lib/src/records/local_record_field_permissions_repository.dart:233:73: Error: Method 'start' cannot be called on 'Stopwatch?' because it is potentially null.
 - 'Stopwatch' is from 'dart:core'.
Try calling using ?. instead.
      final schemaWatch = profileObserver == null ? null : Stopwatch()..start();
                                                                        ^^^^^
lib/src/records/local_record_permissions_repository.dart:237:71: Error: Method 'start' cannot be called on 'Stopwatch?' because it is potentially null.
 - 'Stopwatch' is from 'dart:core'.
Try calling using ?. instead.
    final schemaWatch = profileObserver == null ? null : Stopwatch()..start();
                                                                      ^^^^^
00:00 +0 -1: loading /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart [E]
  Failed to load "/workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart":
  Compilation failed for testPath=/workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart: lib/src/records/local_record_field_permissions_repository.dart:233:73: Error: Method 'start' cannot be called on 'Stopwatch?' because it is potentially null.
   - 'Stopwatch' is from 'dart:core'.
  Try calling using ?. instead.
        final schemaWatch = profileObserver == null ? null : Stopwatch()..start();
                                                                          ^^^^^
  lib/src/records/local_record_permissions_repository.dart:237:71: Error: Method 'start' cannot be called on 'Stopwatch?' because it is potentially null.
   - 'Stopwatch' is from 'dart:core'.
  Try calling using ?. instead.
      final schemaWatch = profileObserver == null ? null : Stopwatch()..start();
                                                                        ^^^^^
  .
00:00 +0 -1: Some tests failed.

Failing tests:
  /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart: loading /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart

```

## Lane B corrected-patch run, interrupted at minute-13 cutoff

```text
00:00 +0: loading /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart
00:00 +0: (setUpAll)
00:00 +0: profiles canonical row and field authorization with RSS samples
00:25 +0 -1: loading /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart [E]
  Bad state: Cannot close sink while adding stream.
  package:stream_channel/src/guarantee_channel.dart 180:7      _GuaranteeSink.close
  package:flutter_tools/src/test/flutter_platform.dart 773:43  FlutterPlatform._startTest
  
One or more uncaught errors occurred shutting down:
  Bad state: Cannot add event while adding stream.
00:25 +0 -1: profiles canonical row and field authorization with RSS samples - did not complete [E]
00:25 +0 -1: (tearDownAll) - did not complete [E]
00:25 +0 -1: Some tests failed.

Failing tests:
  /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart: (tearDownAll) (did not complete)
  /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart: loading /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart
  /workspace/work/ventio-r1-b/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart: profiles canonical row and field authorization with RSS samples (did not complete)

```
