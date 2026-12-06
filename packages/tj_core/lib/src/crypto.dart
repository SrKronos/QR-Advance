import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;

/// AES-256-GCM y derivación de llave por contraseña.
///
/// El canal es público por diseño: cualquiera puede fotografiar la pantalla.
/// Por eso el cifrado no es opcional en despliegues reales, sino el único
/// control que separa "transferencia" de "difusión".
class TjCrypto {
  static const int nonceLen = 12;
  static const int saltLen = 16;
  static const int tagLen = 16;
  static const int keyLen = 32;
  static const int defaultIterations = 100000;

  static Uint8List randomBytes(int n) {
    final r = Random.secure();
    final out = Uint8List(n);
    for (var i = 0; i < n; i++) {
      out[i] = r.nextInt(256);
    }
    return out;
  }

  static Uint8List deriveKey(
    String password,
    Uint8List salt, {
    int iterations = defaultIterations,
    int length = keyLen,
  }) {
    final kdf = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA256Digest(), 64))
      ..init(pc.Pbkdf2Parameters(salt, iterations, length));
    return kdf.process(Uint8List.fromList(password.codeUnits));
  }

  /// Devuelve ciphertext || tag.
  static Uint8List encrypt(Uint8List key, Uint8List nonce, Uint8List plain) {
    final c = pc.GCMBlockCipher(pc.AESEngine())
      ..init(true, pc.AEADParameters(pc.KeyParameter(key), 128, nonce, Uint8List(0)));
    return c.process(plain);
  }

  /// Lanza [TjAuthException] si el tag no valida.
  static Uint8List decrypt(Uint8List key, Uint8List nonce, Uint8List blob) {
    final c = pc.GCMBlockCipher(pc.AESEngine())
      ..init(false, pc.AEADParameters(pc.KeyParameter(key), 128, nonce, Uint8List(0)));
    try {
      return c.process(blob);
    } on pc.InvalidCipherTextException {
      throw TjAuthException('tag GCM inválido: llave incorrecta o datos alterados');
    }
  }
}

class TjAuthException implements Exception {
  final String message;
  TjAuthException(this.message);
  @override
  String toString() => 'TjAuthException: $message';
}
