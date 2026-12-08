import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';

void main() {
  test('metadata cache evicts FIFO at its entry cap', () {
    final cache = LocalRecordFieldMetadataCache();
    for (var index = 0; index < 129; index++) {
      cache.cacheWorkspaceOwner('owner-$index', 'user-$index');
    }

    expect(cache.stats.admissions, 129);
    expect(cache.stats.evictions, 1);
    expect(cache.hasWorkspaceOwner('owner-0'), isFalse);
    expect(cache.hasWorkspaceOwner('owner-1'), isTrue);
  });

  test('metadata cache bypasses oversized entries and releases on dispose', () {
    final cache = LocalRecordFieldMetadataCache();
    cache.cacheWorkspaceOwner('oversized', 'x' * (256 * 1024));

    expect(cache.hasWorkspaceOwner('oversized'), isFalse);
    expect(cache.stats.admissionBypasses, 1);
    expect(cache.stats.peakEstimatedBytes, 0);

    cache.cacheWorkspaceOwner('retained', 'owner');
    expect(cache.hasWorkspaceOwner('retained'), isTrue);
    cache.dispose();
    expect(cache.disposed, isTrue);
    expect(cache.stats.disposals, 1);
    expect(cache.hasWorkspaceOwner('retained'), isFalse);
    expect(cache.workspaceOwner('retained'), isNull);
    cache.cacheWorkspaceOwner('after-dispose', 'owner');
    expect(cache.stats.admissionBypasses, 2);
  });
}
