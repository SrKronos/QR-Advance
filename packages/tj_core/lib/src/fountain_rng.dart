/// splitmix64: generador determinista, rápido y bien distribuido.
///
/// Determinista es el requisito: emisor y receptor deben derivar **los mismos**
/// coeficientes a partir de la misma semilla. Si no coinciden, no hay
/// decodificación posible.
class SplitMix64 {
  int _state;

  SplitMix64(int seed) : _state = seed & 0xFFFFFFFFFFFFFFFF;

  int nextU64() {
    _state = (_state + 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF;
    var z = _state;
    z = ((z ^ (z >>> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF;
    z = ((z ^ (z >>> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF;
    return z ^ (z >>> 31);
  }

  int nextInt(int max) {
    if (max <= 0) throw ArgumentError('max debe ser > 0');
    // Rechazo para eliminar el sesgo del módulo.
    final limit = (0x100000000 ~/ max) * max;
    while (true) {
      final v = nextU64() & 0xFFFFFFFF;
      if (v < limit) return v % max;
    }
  }

  /// `count` índices distintos en `[0, n)`, usando Floyd.
  List<int> distinct(int count, int n) {
    if (count > n) throw ArgumentError('count ($count) > n ($n)');
    final chosen = <int>{};
    final out = <int>[];
    for (var j = n - count; j < n; j++) {
      final t = nextInt(j + 1);
      if (chosen.contains(t)) {
        chosen.add(j);
        out.add(j);
      } else {
        chosen.add(t);
        out.add(t);
      }
    }
    return out;
  }
}

/// Distribución de solitón robusta (Luby). Devuelve el grado de un símbolo.
///
/// Elegir bien esta distribución es lo que hace que un fountain code funcione:
/// demasiados grados 1 y no cubres; demasiados grados altos y nunca cierras.
class RobustSoliton {
  final int k;
  final double c;
  final double delta;
  late final int spike;
  late final List<double> _cdf;

  RobustSoliton(this.k, {this.c = 0.1, this.delta = 0.05}) {
    spike = (k / (_r() + 1e-9)).round().clamp(1, k);
    _cdf = _build();
  }

  double _r() {
    return c * _ln(k / delta) * _sqrt(k.toDouble());
  }

  static double _ln(double x) {
    // log natural por serie: suficiente y sin dependencias raras.
    if (x <= 0) return 0;
    var y = (x - 1) / (x + 1);
    var y2 = y * y;
    var term = y;
    var sum = 0.0;
    for (var n = 1; n < 40; n += 2) {
      sum += term / n;
      term *= y2;
    }
    return 2 * sum;
  }

  static double _sqrt(double x) {
    if (x <= 0) return 0;
    var g = x;
    for (var i = 0; i < 20; i++) {
      g = 0.5 * (g + x / g);
    }
    return g;
  }

  List<double> _build() {
    final p = List<double>.filled(k + 1, 0.0);
    // solitón ideal
    p[1] = 1.0 / k;
    for (var d = 2; d <= k; d++) {
      p[d] = 1.0 / (d * (d - 1));
    }
    // cola robusta
    final r = _r();
    for (var d = 1; d < spike; d++) {
      p[d] += r / (d * k);
    }
    if (spike >= 1 && spike <= k) {
      p[spike] += r * _ln(r / delta) / k;
    }
    final total = p.fold<double>(0, (s, v) => s + v);
    var acc = 0.0;
    for (var d = 1; d <= k; d++) {
      acc += p[d] / total;
      p[d] = acc;
    }
    p[k] = 1.0;
    return p;
  }

  int sample(SplitMix64 rng) {
    final u = (rng.nextU64() & 0xFFFFFF) / 0x1000000;
    var lo = 1, hi = k;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_cdf[mid] >= u) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }
}
