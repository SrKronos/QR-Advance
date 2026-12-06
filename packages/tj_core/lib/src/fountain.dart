import 'dart:typed_data';

import 'bytes.dart';
import 'fountain_rng.dart';

/// Convención de semillas:
///   seed <  0x80000000  → símbolo **sistemático**: es el bloque fuente `seed`.
///   seed >= 0x80000000  → símbolo **redundante**: combinación lineal de bloques
///                          derivada del PRNG con semilla `seed & 0x7FFFFFFF`.
///
/// La parte sistemática es lo que hace esto práctico: el receptor que no pierde
/// nada termina en exactamente k cuadros, sin overhead. Los redundantes solo
/// rellenan los huecos.
const int kSystematicLimit = 0x80000000;
const int kRedundantBase = 0x80000000;

class FountainSymbol {
  final int seed;
  final Uint8List data;
  const FountainSymbol(this.seed, this.data);
}

/// Índices de bloques fuente que combina un símbolo. Determinista.
///
/// La distribución se cachea por `k`: reconstruirla en cada símbolo sería
/// O(k) por cuadro y mataría el rendimiento en archivos grandes.
final Map<int, RobustSoliton> _solitonCache = {};

RobustSoliton _solitonFor(int k) => _solitonCache.putIfAbsent(k, () => RobustSoliton(k));

List<int> symbolIndices(int seed, int k) {
  if (k <= 0) throw ArgumentError('k debe ser > 0');
  if (seed < kSystematicLimit) {
    if (seed >= k) throw ArgumentError('semilla sistemática $seed fuera de rango (k=$k)');
    return [seed];
  }
  final rng = SplitMix64(seed & 0x7FFFFFFF);
  final dist = _solitonFor(k);
  final degree = k == 1 ? 1 : dist.sample(rng);
  return rng.distinct(degree, k);
}

class FountainEncoder {
  final List<Uint8List> blocks;
  final int k;

  FountainEncoder(this.blocks) : k = blocks.length {
    if (k == 0) throw ArgumentError('sin bloques');
  }

  int get blockSize => blocks.first.length;

  /// Símbolo número [index]: los primeros [k] son sistemáticos.
  FountainSymbol symbolAt(int index) {
    if (index < k) {
      return FountainSymbol(index, blocks[index]);
    }
    final seed = kRedundantBase | (index - k);
    final indices = symbolIndices(seed, k);
    final out = Uint8List(blockSize);
    for (final i in indices) {
      xorIntoFast(out, blocks[i]);
    }
    return FountainSymbol(seed, out);
  }

  /// Cuántos símbolos hacen falta para tener alta probabilidad de cierre.
  int get suggestedSymbolCount => (k * 1.08).ceil() + 8;
}

class FountainDecoder {
  final int k;
  final int blockSize;

  final List<Uint8List?> _known;
  final Map<int, List<int>> _byBlock = {};
  final Map<int, _Pending> _pending = {};
  int _nextPendingId = 0;

  int _symbolsSeen = 0;
  int _redundantUsed = 0;

  FountainDecoder({required this.k, required this.blockSize})
      : _known = List<Uint8List?>.filled(k, null);

  int get knownCount => _known.where((b) => b != null).length;
  double get progress => k == 0 ? 1 : knownCount / k;
  bool get isComplete => knownCount == k;
  int get symbolsSeen => _symbolsSeen;
  int get redundantUsed => _redundantUsed;

  /// Devuelve true si el símbolo aportó información nueva.
  bool feed(int seed, Uint8List data) {
    _symbolsSeen++;
    if (seed < kSystematicLimit) {
      if (seed >= k) return false;
      if (_known[seed] != null) return false;
      _resolve(seed, Uint8List.fromList(data));
      return true;
    }
    _redundantUsed++;
    final buf = Uint8List.fromList(data); // no mutar el buffer del llamador
    final indices = symbolIndices(seed, k);
    final rem = <int>[];
    // Reduce contra lo ya conocido.
    for (final i in indices) {
      final known = _known[i];
      if (known != null) {
        xorIntoFast(buf, known);
      } else {
        rem.add(i);
      }
    }
    if (rem.isEmpty) return false; // combinación ya satisfecha
    if (rem.length == 1) {
      _resolve(rem.first, buf);
      return true;
    }
    final id = _nextPendingId++;
    final p = _Pending(rem, buf);
    _pending[id] = p;
    for (final i in rem) {
      (_byBlock[i] ??= []).add(id);
    }
    return true;
  }

  void _resolve(int index, Uint8List value) {
    if (_known[index] != null) return;
    _known[index] = value;
    final pendingIds = _byBlock.remove(index);
    if (pendingIds == null) return;
    for (final id in pendingIds) {
      final p = _pending[id];
      if (p == null) continue;
      p.indices.remove(index);
      xorIntoFast(p.data, value);
      if (p.indices.isEmpty) {
        _pending.remove(id);
      } else if (p.indices.length == 1) {
        _pending.remove(id);
        _unlink(p, id);
        _resolve(p.indices.first, p.data);
      }
    }
  }

  void _unlink(_Pending p, int id) {
    for (final i in p.indices) {
      _byBlock[i]?.remove(id);
    }
  }

  /// Bloques reconstruidos, en orden, concatenados y recortados a [length].
  Uint8List assemble(int length) {
    if (!isComplete) throw StateError('faltan ${k - knownCount} bloques');
    final out = Uint8List(length);
    var o = 0;
    for (var i = 0; i < k; i++) {
      final b = _known[i]!;
      final n = (length - o).clamp(0, b.length);
      out.setRange(o, o + n, b);
      o += n;
      if (o >= length) break;
    }
    return out;
  }
}

class _Pending {
  final List<int> indices;
  final Uint8List data;
  _Pending(this.indices, this.data);
}
