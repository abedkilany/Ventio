import 'dart:convert';

/// Credential-free standalone workspace password policy snapshot.
class LocalPasswordPolicy {
  const LocalPasswordPolicy({
    required this.minimumLength,
    required this.requireUppercase,
    required this.requireLowercase,
    required this.requireNumber,
    required this.requireSpecialCharacter,
    required this.revision,
  });

  static const defaults = LocalPasswordPolicy(
    minimumLength: 15,
    requireUppercase: false,
    requireLowercase: false,
    requireNumber: false,
    requireSpecialCharacter: false,
    revision: 1,
  );

  final int minimumLength;
  final bool requireUppercase;
  final bool requireLowercase;
  final bool requireNumber;
  final bool requireSpecialCharacter;
  final int revision;

  bool accepts(String password) {
    if (!isValidMinimumLength(minimumLength) ||
        revision < 1 ||
        utf8.encode(password).length > 1024 ||
        password.runes.length < minimumLength) {
      return false;
    }
    if (requireUppercase && !RegExp(r'[A-Z]').hasMatch(password)) return false;
    if (requireLowercase && !RegExp(r'[a-z]').hasMatch(password)) return false;
    if (requireNumber && !RegExp(r'[0-9]').hasMatch(password)) return false;
    final hasAsciiSymbol = password.codeUnits.any(
      (unit) =>
          (unit >= 33 && unit <= 47) ||
          (unit >= 58 && unit <= 64) ||
          (unit >= 91 && unit <= 96) ||
          (unit >= 123 && unit <= 126),
    );
    if (requireSpecialCharacter && !hasAsciiSymbol) {
      return false;
    }
    return true;
  }

  static bool isValidMinimumLength(int value) => value >= 1 && value <= 1024;
}
