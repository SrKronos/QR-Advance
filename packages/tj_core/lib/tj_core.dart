/// TJ-CORE: protocolo de transferencia óptica sin red.
///
/// Un emisor dibuja cuadros en una pantalla; un receptor los captura con una
/// cámara. Sin handshake, sin asociación, sin pila de red.
library;

export 'src/bytes.dart';
export 'src/compress.dart';
export 'src/crypto.dart';
export 'src/fountain.dart';
export 'src/fountain_rng.dart' show SplitMix64, RobustSoliton;
export 'src/frame.dart';
export 'src/qr_profile.dart';
export 'src/session.dart';
