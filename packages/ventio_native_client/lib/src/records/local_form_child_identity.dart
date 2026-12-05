// Internal, transient edit bookkeeping. The identity is not part of the
// projected business values, serialization, or authorization decisions.
final _childIdentities = Expando<_LocalFormChildIdentity>();

final class _LocalFormChildIdentity {
  const _LocalFormChildIdentity(this.session, this.identity);

  final Object session;
  final String identity;
}

void rememberLocalFormChildIdentity(
  Map<String, dynamic> projectedRow,
  Object session,
  String identity,
) {
  _childIdentities[projectedRow] = _LocalFormChildIdentity(session, identity);
}

String? localFormChildIdentity(Map projectedRow, Object? session) {
  final entry = _childIdentities[projectedRow];
  return entry != null && identical(entry.session, session)
      ? entry.identity
      : null;
}
