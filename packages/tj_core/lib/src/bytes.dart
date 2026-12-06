import 'dart:typed_data';

/// Escritor binario big-endian. Sin dependencias, sin sorpresas.
class ByteWriter {
  final BytesBuilder _b = BytesBuilder(copy: false);

  int get length => _b.length;

  void u8(int v) => _b.addByte(v & 0xFF);

  void u16(int v) {
    _b.addByte((v >> 8) & 0xFF);
    _b.addByte(v & 0xFF);
  }

  void u32(int v) {
    _b.addByte((v >> 24) & 0xFF);
    _b.addByte((v >> 16) & 0xFF);
    _b.addByte((v >> 8) & 0xFF);
    _b.addByte(v & 0xFF);
  }

  void raw(List<int> bytes) => _b.add(bytes);

  Uint8List takeBytes() => _b.takeBytes();
}

/// Lector binario big-endian. Lanza [RangeError] si se acaba el buffer.
class ByteReader {
  final Uint8List _d;
  int _o = 0;

  ByteReader(this._d);

  int get offset => _o;
  int get remaining => _d.length - _o;
  bool get isDone => _o >= _d.length;

  int u8() {
    if (_o + 1 > _d.length) throw RangeError('buffer agotado en u8');
    return _d[_o++];
  }

  int u16() {
    if (_o + 2 > _d.length) throw RangeError('buffer agotado en u16');
    final v = (_d[_o] << 8) | _d[_o + 1];
    _o += 2;
    return v;
  }

  int u32() {
    if (_o + 4 > _d.length) throw RangeError('buffer agotado en u32');
    final v = (_d[_o] << 24) | (_d[_o + 1] << 16) | (_d[_o + 2] << 8) | _d[_o + 3];
    _o += 4;
    return v & 0xFFFFFFFF;
  }

  Uint8List raw(int n) {
    if (_o + n > _d.length) throw RangeError('buffer agotado en raw($n)');
    final out = Uint8List.sublistView(_d, _o, _o + n);
    _o += n;
    return out;
  }
}

/// XOR en sitio: `a ^= b`. `a` puede ser más largo que `b`.
void xorInto(Uint8List a, Uint8List b) {
  for (var i = 0; i < b.length; i++) {
    a[i] ^= b[i];
  }
}

/// XOR palabra a palabra (8 bytes por vuelta) para bloques grandes.
/// Cae a byte a byte si algún buffer no está alineado a 8 bytes: las vistas de
/// `Uint8List` pueden empezar en cualquier offset y `asUint64List` lo exige.
void xorIntoFast(Uint8List a, Uint8List b) {
  final n = b.length;
  if (a.offsetInBytes % 8 != 0 || b.offsetInBytes % 8 != 0) {
    xorInto(a, b);
    return;
  }
  final n8 = n & ~7;
  if (n8 > 0) {
    final a64 = a.buffer.asUint64List(a.offsetInBytes, n8 >> 3);
    final b64 = b.buffer.asUint64List(b.offsetInBytes, n8 >> 3);
    for (var j = 0; j < a64.length; j++) {
      a64[j] ^= b64[j];
    }
  }
  for (var i = n8; i < n; i++) {
    a[i] ^= b[i];
  }
}

Uint8List concat(List<List<int>> parts) {
  final total = parts.fold<int>(0, (s, p) => s + p.length);
  final out = Uint8List(total);
  var o = 0;
  for (final p in parts) {
    out.setRange(o, o + p.length, p);
    o += p.length;
  }
  return out;
}
