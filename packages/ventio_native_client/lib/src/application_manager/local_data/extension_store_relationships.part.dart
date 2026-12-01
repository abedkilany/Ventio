part of '../local_extension_store.dart';

const _relationshipLinksTable = localRelationshipLinksTableName;

Future<void> _createRelationshipLinksTable(DatabaseExecutor database) async {
  await database.execute('''
    CREATE TABLE IF NOT EXISTS $_relationshipLinksTable (
      module_id TEXT NOT NULL,
      relationship_id TEXT NOT NULL,
      source_doctype TEXT NOT NULL,
      source_record_id TEXT NOT NULL,
      target_record_id TEXT NOT NULL,
      organization_id TEXT NOT NULL,
      company_id TEXT NOT NULL,
      branch_id TEXT NOT NULL,
      created_at_utc TEXT NOT NULL,
      PRIMARY KEY (module_id, source_doctype, relationship_id, source_record_id, target_record_id),
      FOREIGN KEY (source_record_id) REFERENCES local_extension_records(record_id)
        ON DELETE RESTRICT,
      FOREIGN KEY (target_record_id) REFERENCES local_extension_records(record_id)
        ON DELETE RESTRICT
    )
  ''');
  await database.execute('''
    CREATE INDEX IF NOT EXISTS local_relationship_links_target
    ON $_relationshipLinksTable(module_id, source_doctype, relationship_id, target_record_id)
  ''');
}

Future<void> _migrateRelationshipLinkIdentity(Database database) async {
  final tables = await database.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
    [_relationshipLinksTable],
  );
  if (tables.isEmpty) {
    // S014's independent v17 database has numbering counters but predates
    // relationship storage. Create the final relationship shape directly.
    await _createRelationshipLinksTable(database);
    return;
  }

  final columns = await database.rawQuery(
    'PRAGMA table_info($_relationshipLinksTable)',
  );
  if (columns.any((column) => column['name'] == 'source_doctype')) return;

  final invalidLinks = await database.rawQuery('''
    SELECT COUNT(*) AS link_count
    FROM $_relationshipLinksTable AS links
    LEFT JOIN $_recordsTable AS source ON source.record_id = links.source_record_id
    LEFT JOIN $_recordsTable AS target ON target.record_id = links.target_record_id
    WHERE source.record_id IS NULL OR target.record_id IS NULL
  ''');
  if ((invalidLinks.single['link_count']! as int) != 0) {
    throw StateError(
      'Relationship identity migration found links without matching record identities.',
    );
  }

  await database.execute(
    'DROP INDEX IF EXISTS local_relationship_links_target',
  );
  await database.execute(
    'ALTER TABLE $_relationshipLinksTable RENAME TO local_relationship_links_v17',
  );
  await _createRelationshipLinksTable(database);
  await database.execute('''
    INSERT INTO $_relationshipLinksTable (
      module_id, relationship_id, source_doctype, source_record_id,
      target_record_id, organization_id, company_id, branch_id, created_at_utc
    )
    SELECT links.module_id, links.relationship_id, source.doctype_name,
      links.source_record_id, links.target_record_id, links.organization_id,
      links.company_id, links.branch_id, links.created_at_utc
    FROM local_relationship_links_v17 AS links
    JOIN $_recordsTable AS source ON source.record_id = links.source_record_id
  ''');
  await database.execute('DROP TABLE local_relationship_links_v17');
}
