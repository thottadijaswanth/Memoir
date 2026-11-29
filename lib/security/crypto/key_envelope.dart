import 'dart:convert';
import 'dart:typed_data';

/// Authenticated AES-256-GCM payload storing nonce, ciphertext, and 16-byte MAC.
class EncryptedPayload {
  const EncryptedPayload({
    required this.nonce,
    required this.cipherText,
    required this.mac,
  });

  final Uint8List nonce;
  final Uint8List cipherText;
  final Uint8List mac;

  Map<String, dynamic> toJson() => {
    'n': base64Encode(nonce),
    'c': base64Encode(cipherText),
    'm': base64Encode(mac),
  };

  factory EncryptedPayload.fromJson(Map<String, dynamic> json) {
    return EncryptedPayload(
      nonce: Uint8List.fromList(base64Decode(json['n'] as String)),
      cipherText: Uint8List.fromList(base64Decode(json['c'] as String)),
      mac: Uint8List.fromList(base64Decode(json['m'] as String)),
    );
  }

  String toJsonString() => jsonEncode(toJson());

  factory EncryptedPayload.fromJsonString(String raw) =>
      EncryptedPayload.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

/// Argon2id parameters stored with key metadata for forward compatibility.
class KdfParams {
  const KdfParams({
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
    required this.hashLength,
  });

  final int memoryKiB;
  final int iterations;
  final int parallelism;
  final int hashLength;

  static const production = KdfParams(
    memoryKiB: 32768, // 32 MiB
    iterations: 3,
    parallelism: 2,
    hashLength: 32,
  );

  /// Lighter parameters used only in fast automated unit tests when explicitly chosen.
  static const fastTest = KdfParams(
    memoryKiB: 4096,
    iterations: 2,
    parallelism: 1,
    hashLength: 32,
  );

  Map<String, dynamic> toJson() => {
    'mem': memoryKiB,
    'it': iterations,
    'par': parallelism,
    'len': hashLength,
  };

  factory KdfParams.fromJson(Map<String, dynamic> json) => KdfParams(
    memoryKiB: json['mem'] as int,
    iterations: json['it'] as int,
    parallelism: json['par'] as int,
    hashLength: json['len'] as int,
  );
}

/// Envelope protecting the random 256-bit Master Encryption Key (MEK)
/// independently under both the user's password and recovery key.
class KeyEnvelope {
  const KeyEnvelope({
    required this.version,
    required this.vaultId,
    required this.kdfParams,
    required this.passwordSalt,
    required this.passwordWrappedMek,
    required this.recoverySalt,
    required this.recoveryWrappedMek,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.isLocalPasswordOnly = false,
  });

  final int version;
  final String vaultId;
  final KdfParams kdfParams;
  final Uint8List passwordSalt;
  final EncryptedPayload passwordWrappedMek;
  final Uint8List recoverySalt;
  final EncryptedPayload recoveryWrappedMek;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;

  /// True when this device re-wrapped the shared MEK under a device-local password
  /// and should not overwrite the shared cloud password wrapper on Google Drive.
  final bool isLocalPasswordOnly;

  KeyEnvelope copyWith({
    KdfParams? kdfParams,
    Uint8List? passwordSalt,
    EncryptedPayload? passwordWrappedMek,
    Uint8List? recoverySalt,
    EncryptedPayload? recoveryWrappedMek,
    DateTime? updatedAtUtc,
    bool? isLocalPasswordOnly,
  }) {
    return KeyEnvelope(
      version: version,
      vaultId: vaultId,
      kdfParams: kdfParams ?? this.kdfParams,
      passwordSalt: passwordSalt ?? this.passwordSalt,
      passwordWrappedMek: passwordWrappedMek ?? this.passwordWrappedMek,
      recoverySalt: recoverySalt ?? this.recoverySalt,
      recoveryWrappedMek: recoveryWrappedMek ?? this.recoveryWrappedMek,
      createdAtUtc: createdAtUtc,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      isLocalPasswordOnly: isLocalPasswordOnly ?? this.isLocalPasswordOnly,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    'vaultId': vaultId,
    'kdf': kdfParams.toJson(),
    'pwSalt': base64Encode(passwordSalt),
    'pwWrappedMek': passwordWrappedMek.toJson(),
    'recSalt': base64Encode(recoverySalt),
    'recWrappedMek': recoveryWrappedMek.toJson(),
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    if (isLocalPasswordOnly) 'isLocalOnly': true,
  };

  factory KeyEnvelope.fromJson(Map<String, dynamic> json) => KeyEnvelope(
    version: json['version'] as int,
    vaultId: json['vaultId'] as String,
    kdfParams: KdfParams.fromJson(json['kdf'] as Map<String, dynamic>),
    passwordSalt: Uint8List.fromList(base64Decode(json['pwSalt'] as String)),
    passwordWrappedMek: EncryptedPayload.fromJson(
      json['pwWrappedMek'] as Map<String, dynamic>,
    ),
    recoverySalt: Uint8List.fromList(base64Decode(json['recSalt'] as String)),
    recoveryWrappedMek: EncryptedPayload.fromJson(
      json['recWrappedMek'] as Map<String, dynamic>,
    ),
    createdAtUtc: DateTime.parse(json['createdAtUtc'] as String).toUtc(),
    updatedAtUtc: DateTime.parse(json['updatedAtUtc'] as String).toUtc(),
    isLocalPasswordOnly: (json['isLocalOnly'] as bool?) ?? false,
  );

  String toJsonString() => jsonEncode(toJson());

  factory KeyEnvelope.fromJsonString(String raw) =>
      KeyEnvelope.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}
