/// A deliberately small, bounded regular-expression subset for declarative
/// text validation. Matching uses a finite-state simulation rather than Dart's
/// backtracking regular-expression engine.
class SafeTextPattern {
  SafeTextPattern._(this._atoms);

  static const int maxPatternScalars = 128;
  static const int maxInputScalars = 4096;

  final List<_PatternAtom> _atoms;

  static SafeTextPattern parse(String source) {
    final runes = source.runes.toList(growable: false);
    if (runes.isEmpty || runes.length > maxPatternScalars) {
      throw const FormatException(
        'Pattern length is outside its allowed bound.',
      );
    }
    final atoms = <_PatternAtom>[];
    var index = 0;
    while (index < runes.length) {
      final rune = runes[index++];
      late final _CharacterMatcher matcher;
      if (rune == 0x2E) {
        matcher = const _AnyCharacterMatcher();
      } else if (rune == 0x5B) {
        var negated = false;
        if (index < runes.length && runes[index] == 0x5E) {
          negated = true;
          index++;
        }
        final ranges = <_CharacterRange>[];
        var closed = false;
        while (index < runes.length) {
          if (runes[index] == 0x5D) {
            index++;
            closed = true;
            break;
          }
          final first = _readClassRune(runes, index);
          index = first.nextIndex;
          if (index + 1 < runes.length &&
              runes[index] == 0x2D &&
              runes[index + 1] != 0x5D) {
            final last = _readClassRune(runes, index + 1);
            if (first.rune > last.rune) {
              throw const FormatException(
                'Pattern character range is reversed.',
              );
            }
            ranges.add(_CharacterRange(first.rune, last.rune));
            index = last.nextIndex;
          } else {
            ranges.add(_CharacterRange(first.rune, first.rune));
          }
        }
        if (!closed || ranges.isEmpty) {
          throw const FormatException('Pattern character class is malformed.');
        }
        matcher = _CharacterClassMatcher(ranges, negated);
      } else if (rune == 0x5C) {
        if (index >= runes.length || !_isEscapable(runes[index])) {
          throw const FormatException('Pattern escape is unsupported.');
        }
        matcher = _LiteralCharacterMatcher(runes[index++]);
      } else {
        if (_isUnsupportedMeta(rune)) {
          throw const FormatException('Pattern syntax is unsupported.');
        }
        matcher = _LiteralCharacterMatcher(rune);
      }

      var repetition = _PatternRepetition.once;
      if (index < runes.length) {
        repetition = switch (runes[index]) {
          0x3F => _PatternRepetition.optional,
          0x2A => _PatternRepetition.zeroOrMore,
          0x2B => _PatternRepetition.oneOrMore,
          _ => _PatternRepetition.once,
        };
        if (repetition != _PatternRepetition.once) {
          index++;
          if (index < runes.length &&
              const {0x3F, 0x2A, 0x2B}.contains(runes[index])) {
            throw const FormatException('Pattern repetition is malformed.');
          }
        }
      }
      atoms.add(_PatternAtom(matcher, repetition));
    }
    return SafeTextPattern._(List.unmodifiable(atoms));
  }

  bool matches(String value) {
    final runes = value.runes.toList(growable: false);
    if (runes.length > maxInputScalars) return false;
    var states = List<bool>.filled(_atoms.length + 1, false);
    states[0] = true;
    _applyEpsilonTransitions(states);
    for (final rune in runes) {
      final next = List<bool>.filled(_atoms.length + 1, false);
      for (var state = 0; state < _atoms.length; state++) {
        if (!states[state]) continue;
        final atom = _atoms[state];
        if (!atom.matcher.matches(rune)) continue;
        switch (atom.repetition) {
          case _PatternRepetition.once:
          case _PatternRepetition.optional:
            next[state + 1] = true;
          case _PatternRepetition.zeroOrMore:
            next[state] = true;
          case _PatternRepetition.oneOrMore:
            next[state] = true;
            next[state + 1] = true;
        }
      }
      _applyEpsilonTransitions(next);
      states = next;
    }
    return states[_atoms.length];
  }

  void _applyEpsilonTransitions(List<bool> states) {
    for (var index = 0; index < _atoms.length; index++) {
      if (states[index] &&
          (_atoms[index].repetition == _PatternRepetition.optional ||
              _atoms[index].repetition == _PatternRepetition.zeroOrMore)) {
        states[index + 1] = true;
      }
    }
  }

  static ({int rune, int nextIndex}) _readClassRune(
    List<int> runes,
    int index,
  ) {
    final rune = runes[index];
    if (rune != 0x5C) return (rune: rune, nextIndex: index + 1);
    if (index + 1 >= runes.length || !_isClassEscapable(runes[index + 1])) {
      throw const FormatException(
        'Pattern character class escape is unsupported.',
      );
    }
    return (rune: runes[index + 1], nextIndex: index + 2);
  }

  static bool _isEscapable(int rune) => const {
        0x5C,
        0x2E,
        0x5B,
        0x5D,
        0x2A,
        0x2B,
        0x3F,
        0x5E,
        0x24,
        0x7C,
        0x28,
        0x29,
        0x7B,
        0x7D,
      }.contains(rune);

  static bool _isClassEscapable(int rune) =>
      const {0x5C, 0x5D, 0x5B, 0x2D, 0x5E}.contains(rune);

  static bool _isUnsupportedMeta(int rune) => const {
        0x5C,
        0x5B,
        0x5D,
        0x2A,
        0x2B,
        0x3F,
        0x5E,
        0x24,
        0x7C,
        0x28,
        0x29,
        0x7B,
        0x7D,
      }.contains(rune);
}

enum _PatternRepetition { once, optional, zeroOrMore, oneOrMore }

class _PatternAtom {
  const _PatternAtom(this.matcher, this.repetition);

  final _CharacterMatcher matcher;
  final _PatternRepetition repetition;
}

abstract interface class _CharacterMatcher {
  bool matches(int rune);
}

class _LiteralCharacterMatcher implements _CharacterMatcher {
  const _LiteralCharacterMatcher(this.expected);

  final int expected;

  @override
  bool matches(int rune) => rune == expected;
}

class _AnyCharacterMatcher implements _CharacterMatcher {
  const _AnyCharacterMatcher();

  @override
  bool matches(int rune) => true;
}

class _CharacterClassMatcher implements _CharacterMatcher {
  _CharacterClassMatcher(List<_CharacterRange> ranges, this.negated)
      : ranges = List.unmodifiable(ranges);

  final List<_CharacterRange> ranges;
  final bool negated;

  @override
  bool matches(int rune) {
    final contains = ranges.any((range) => range.contains(rune));
    return negated ? !contains : contains;
  }
}

class _CharacterRange {
  const _CharacterRange(this.first, this.last);

  final int first;
  final int last;

  bool contains(int rune) => first <= rune && rune <= last;
}
