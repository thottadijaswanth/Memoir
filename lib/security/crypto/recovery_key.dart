import 'dart:math';
import 'dart:typed_data';

/// Generates and normalizes 160-bit Crockford Base32 recovery keys.
///
/// Alphabet excludes I, L, O, U to avoid visual ambiguity when writing down
/// or transcribing a key manually.
abstract final class RecoveryKeyCodec {
  static const String _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const int entropyBytes = 20; // 160 bits -> 32 Base32 chars
  static const int expectedLength = 32;

  /// Generates a fresh 160-bit cryptographically secure recovery key formatted
  /// as eight 4-character groups: `XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`.
  static String generate() {
    final rng = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(entropyBytes, (_) => rng.nextInt(256)),
    );
    final encoded = _encodeBase32(bytes);
    return format(encoded);
  }

  /// Normalizes user input by stripping separators and mapping ambiguous chars.
  static String normalize(String input) {
    final buffer = StringBuffer();
    for (final rune in input.toUpperCase().runes) {
      final ch = String.fromCharCode(rune);
      if (ch == '-' || ch == ' ' || ch == '\n' || ch == '\r' || ch == '\t') {
        continue;
      }
      final mapped = switch (ch) {
        'I' || 'L' => '1',
        'O' => '0',
        _ => ch,
      };
      if (_alphabet.contains(mapped)) {
        buffer.write(mapped);
      } else {
        // Preserve invalid characters so validation fails cleanly.
        buffer.write(mapped);
      }
    }
    return buffer.toString();
  }

  /// Validates that [input] normalizes to 32 valid Crockford Base32 chars.
  static bool isValidFormat(String input) {
    final norm = normalize(input);
    if (norm.length != expectedLength) return false;
    for (var i = 0; i < norm.length; i++) {
      if (!_alphabet.contains(norm[i])) return false;
    }
    return true;
  }

  /// Formats a normalized 32-char string into hyphenated 4-char blocks.
  static String format(String normalized) {
    final clean = normalize(normalized);
    final groups = <String>[];
    for (var i = 0; i < clean.length; i += 4) {
      final end = min(i + 4, clean.length);
      groups.add(clean.substring(i, end));
    }
    return groups.join('-');
  }

  static String _encodeBase32(Uint8List bytes) {
    final out = StringBuffer();
    var buffer = 0;
    var bitsLeft = 0;
    for (final byte in bytes) {
      buffer = (buffer << 8) | byte;
      bitsLeft += 8;
      while (bitsLeft >= 5) {
        final index = (buffer >> (bitsLeft - 5)) & 0x1F;
        bitsLeft -= 5;
        out.write(_alphabet[index]);
      }
    }
    if (bitsLeft > 0) {
      final index = (buffer << (5 - bitsLeft)) & 0x1F;
      out.write(_alphabet[index]);
    }
    return out.toString();
  }
}
