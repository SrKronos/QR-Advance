/// Versión visible de la app, en paralelo a `pubspec.yaml`.
///
/// El APK universal sale con versionCode **2001**; los APK por ABI llevan un
/// desplazamiento que añade el empaquetador (armeabi-v7a 3001, arm64-v8a 4001,
/// x86_64 6001). El registro informa esta base y el ABI del dispositivo: con
/// los dos datos se sabe exactamente qué APK tiene instalado el usuario.
const String kAppVersion = '1.0.0 · base 2001';
