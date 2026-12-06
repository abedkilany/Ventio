import 'package:flutter/material.dart';

import '../records/stage096_internal_note_models.dart';

/// Renders note content literally. Keep this out of ordinary comment, search,
/// report, print and export surfaces; authorization must happen before data is
/// passed to this widget.
class Stage096InternalNoteText extends StatelessWidget {
  const Stage096InternalNoteText({super.key, required this.note});

  final LocalInternalNote note;

  @override
  Widget build(BuildContext context) => Text(note.body);
}
