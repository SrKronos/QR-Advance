# TJ-CORE

Transferencia óptica de archivos sin red. Un monitor emite, una cámara recibe.

```
   Windows (TJ-CORE)                      Android/iOS (TJ-Traductor)
   ┌──────────────┐                       ┌──────────────┐
   │ archivo      │                       │ cámara       │
   │  ↓ comprime  │   luz, no radio       │  ↓ muestreo  │
   │  ↓ cifra     │  ──────────────────►  │  ↓ fountain  │
   │  ↓ fountain  │                       │  ↓ verifica  │
   │  pantalla    │                       │ archivo      │
   └──────────────┘                       └──────────────┘
```

## Por qué existe

WiFi y Bluetooth son canales con estado, handshake y superficie de ataque.
TJ-CORE usa un canal **unidireccional y sin estado**: la pantalla emite, la
cámara recibe, nadie negocia nada.

| Propiedad | Consecuencia |
|---|---|
| Unidireccional | no hay handshake, no hay MAC, no hay asociación |
| Sin estado | perder cuadros no reinicia nada (fountain codes) |
| Cifrado de extremo | el canal es público por diseño; el secreto es la llave |
| Air-gapped | el archivo nunca toca una pila de red |

## Estado

| Componente | Estado |
|---|---|
| Formato de cuadro v1 | ✅ probado (18 tests) |
| Fountain codes (solitón robusto) | ✅ probado con 30% de pérdida |
| AES-256-GCM + PBKDF2 | ✅ probado |
| Deflate condicional | ✅ probado |
| Perfil QR (1 bit/módulo) | ✅ verificado con zxing-cpp y con MLKit |
| Emisión en pantalla | ✅ captura decodificada desde el escritorio |
| App de escritorio `tj_convert` | ✅ compila, arranca y emite |
| APK de `tj_traductor` | ✅ compila, instala y arranca (sin permisos de red) |
| Canal óptico en Android | ✅ MLKit → AES-GCM → byte idéntico (emulador; falta cámara física) |
| Rejilla 2×2 (×4 de caudal) | ✅ MLKit lee los 4 QR byte-exactos a 1080p (4 px/módulo) |
| Avisos sonoros en el teléfono | ✅ latido, sincronizado y fin (sin micrófono ni permisos) |
| Vista previa del archivo recibido | ✅ miniatura, dimensiones, texto e icono |
| Registro de diagnóstico | ✅ copiar / compartir, verificado en emulador |
| Perfil chroma (3 bits/módulo) | 🔬 medido en simulación, sin implementar |

## Cómo ejecutar

```bash
# escritorio: abre el selector
cd apps/tj_convert && flutter run -d windows

# escritorio en modo kiosco / demo (salta el selector)
build\windows\x64\runner\Release\tj_convert.exe C:\ruta\archivo.bin

# y con la rejilla 2×2 desde el arranque
build\windows\x64\runner\Release\tj_convert.exe C:\ruta\archivo.bin --rejilla

# móvil
cd apps/tj_traductor && flutter run -d <dispositivo>
```

Para compilar el APK:

```bash
cd apps/tj_traductor && flutter build apk --release --split-per-abi
```

El APK pide **solo** `CAMERA` y un permiso de firma propio que AndroidX añade
para proteger sus receptores internos
(`com.tjcore.tj_traductor.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`): no lo puede
obtener otra app y no da acceso a nada. `INTERNET` y `ACCESS_NETWORK_STATE` los
inyectaba la telemetría de MLKit; se eliminan en `AndroidManifest.xml` con
`tools:node="remove"`. Una app que se vende como air-gapped no debería poder
abrir un socket, y esta no puede.

## Cuando algo falla: diagnóstico en la app

Un fallo real ocurre con una cámara real: autofoco cazando, reflejo en el
monitor, PWM de pantalla. Sin registro, "no funcionó" es todo lo que se puede
reportar. El icono de insecto en la barra superior abre un registro con el
modelo de teléfono, la versión de Android y su ABI, la resolución y densidad de
la pantalla, cada manifiesto leído, el progreso cada 10 % y cualquier excepción
con su traza.

Dos botones: **Copiar** (pegar en un chat) y **Compartir** (manda el `.txt` por
WhatsApp o correo). Compartir es un `Intent` local: no usa red.

Nunca registra la contraseña ni el contenido del archivo. Los cuadros
descartados se cuentan en lugar de listarse: a 12 fps serían cientos de líneas
por minuto y taparían lo que importa.

El archivo recibido se guarda en el almacenamiento externo propio de la app
—visible desde un gestor de archivos— y la pantalla de resultado ofrece
**Compartir archivo** para sacarlo de ahí en un toque.

## Evidencia visual

`demo/ui_home.png` — panel de configuración, con el selector de celdas y las
estadísticas de caudal.
`demo/ui_emision.png` — emisión real. Ese archivo se decodificó con zxing-cpp
desde la captura de pantalla: `TJC1`, versión 1, tipo símbolo, sesión `62598C7A`,
1.210 bytes. Es decir, la cadena completa funciona **sin cámara de teléfono**:
píxeles en pantalla → decodificador externo → cuadro válido.

`demo/android_pantalla.png` — la app de release en el emulador, con el altavoz de
avisos en la barra superior.
`demo/android_diagnostico.png` — la hoja de diagnóstico con versión, ABI,
pantalla y registro. Incluye la línea `AUDIO listo · con sonido`, que es la
prueba de que los tres WAV se empaquetaron y el reproductor arrancó.
`demo/android_compartir.png` — el `.txt` del registro en la hoja de compartir del
sistema, que es el camino a WhatsApp.

`demo/rejilla_emision.png` — la rejilla 2×2 real, capturada de la pantalla a
1920×1080 (recortada la barra de tareas). zxing-cpp lee los **cuatro** códigos de esa única imagen: un
manifiesto y tres símbolos con la misma sesión (`41E0C69F`), 1.210 B cada uno.
Es la prueba de que el aumento de caudal no depende del lector de turno.

Un detalle que costó entender: si el archivo es muy compresible, `k` baja a 1 y
todos los cuadros de símbolo son idénticos. Con datos incompresibles —el caso
real— las cuatro celdas llevan cuadros distintos.


## Verificación end-to-end

No basta con que el codificador y el decodificador se entiendan: hay que
comprobar que **un lector ajeno** lee lo que dibujamos. El circuito fue:

```
archivo 100 KB
  → TjEncoder  (86 bloques de 1200 B)
  → 110 cuadros
  → matrices QR v25 renderizadas a PGM (6 px/módulo, 4 módulos de silencio)
  → zxing-cpp  (motor de la mayoría de lectores del mundo)
  → TjDecoder
  → archivo reconstruido
```

Resultado: **110/110 cuadros decodificados byte-exactos**, 86/86 bloques,
archivo final **idéntico byte a byte**. La capa visual no introduce ni un bit
de diferencia.

Reproducir:

```bash
cd packages/tj_core
dart run tool/dump_frames.dart ../../demo/frames 110
python ../../demo/verificar_qr.py ../../demo/frames
dart run tool/verify_roundtrip.dart ../../demo/frames
```

## Verificación en Android

El escritorio no prueba el lector real. Las pruebas de integración entregan a
MLKit PNGs de cuadros TJ-CORE generados byte a byte (sin pasar por el motor
gráfico, que en una prueba puede devolver un lienzo vacío) y exigen los mismos
bytes de vuelta:

```bash
cd apps/tj_traductor

# cuatro cuadros, cinco segundos: manifiesto y símbolos
flutter test integration_test/manifiesto_test.dart -d <dispositivo>

# ciclo completo: sin cifrar y con AES-GCM, incluida la llave equivocada
flutter test integration_test/canal_optico_test.dart -d <dispositivo>

# rejilla 2×2: exige los cuatro QR de una sola captura, byte a byte
flutter test integration_test/rejilla_test.dart -d <dispositivo>
```

La tercera es la que decide si la rejilla es viable. A 1920×1080 el emisor deja
**4 px por módulo** y MLKit devuelve **4 de 4**; a 1280×720 baja a 2 px/módulo y
devuelve solo 2 de 4. Por eso el emisor calcula esa densidad mientras se
configura y avisa cuando la ventana es demasiado pequeña.

La segunda reconstruye el archivo original **byte a byte** tras pasar por
`rawBytesOf` y `TjDecoder` dentro de ART: valida a la vez el payload binario, el
fountain code de 64 bits y pointycastle. Es la prueba que encontró el fallo del
relleno del manifiesto.

Los mismos PNG se pueden verificar en el escritorio, que es la forma de saber si
un fallo es del lector o del codificador:

```bash
cd packages/tj_core
dart run tool/manifest_check.dart ../../demo/manifest_check
cd ../..
python tools/verificar_pngs.py demo/manifest_check
```

## Decisiones de diseño que importan

### Un manifiesto cada 24 cuadros

Cuesta 4,2% del ancho de banda y evita que un receptor que entra tarde tenga que
esperar a un ciclo completo. A 12 fps de un QR son 2 s; con la rejilla 2×2 son
48 cuadros/s, así que medio segundo.

### Todos los cuadros miden lo mismo — y el relleno no es uniforme

El manifiesto ocupa ~70 B; un símbolo, 1.210. Se rellena hasta la longitud
exacta porque, si no, su QR sería de una versión menor y **los patrones de
localización cambiarían de posición** cada 24 cuadros: la cámara perdería el
anclaje justo cuando intenta corregir el error.

Ese relleno empezó siendo ceros, y ahí apareció un fallo que solo se ve en un
teléfono: zxing-cpp leía el cuadro y MLKit **no lo detectaba nunca**. Mil bytes
idénticos se convierten en un bloque blanco enorme dentro del QR; el detector de
MLKit no lo encontraba a 5, 8, 10 ni 14 px/módulo, mientras los cuadros de
símbolo —con datos variados— se leían byte-exactos. Ahora el relleno son bytes
pseudoaleatorios derivados del `sessionId`: el decodificador los ignora, el
cuadro sigue siendo idéntico en cada ciclo y MLKit lo lee. Queda una prueba de
regresión en `integration_test/manifiesto_test.dart` que tarda cinco segundos.

De paso desaparece un parpadeo: el manifiesto ya no es un cuadro mucho más
blanco que los demás, así que la exposición de la cámara deja de corregirse cada
dos segundos justo cuando intenta leer.

### Fountain codes, no chunks numerados

Un chunk numerado obliga a reenviar todo si se pierde un cuadro. Un fountain
code permite cerrar con **cualquier** subconjunto de ~1,08 k cuadros, en
cualquier orden. Los primeros k son sistemáticos (los bloques crudos): quien no
pierde nada termina en exactamente k cuadros, sin overhead.

### La generación de QR vive en un isolate

Medido: 15 ms por cuadro. En el hilo de UI son tirones a 12 fps; en un isolate es
el 18% de un núcleo y la interfaz sigue a 60 Hz.

### Se dibuja una imagen, no 13.689 rectángulos

Un QR v25 tiene 117×117 módulos. Convertir cada cuadro en una `ui.Image` con
`FilterQuality.none` da 1 llamada de dibujo y bordes duros en cualquier pantalla.

### Cuatro cuadros por imagen, no más fps

La cámara no analiza a cualquier ritmo: MLKit entrega un número acotado de
imágenes por segundo, y pedirle 48 fps al emisor no cambia eso. La rejilla 2×2
mete **cuatro cuadros distintos en cada imagen**, así que el caudal se multiplica
por cuatro sin exigirle más a la pantalla ni al teléfono.

Medido en el emulador con `rejilla_test.dart`:

| Pantalla | Píxeles/módulo | QR leídos |
|---|---|---|
| 1920×1080 | 4 | **4 de 4**, byte-exactos |
| 1280×720 | 2 | 2 de 4 |

De ahí la regla: **4 px/módulo es el mínimo fiable**. El panel del emisor calcula
esa densidad con el tamaño real de la ventana y avisa en ámbar si no llega. Cada
actualización de pantalla lleva cuatro cuadros nuevos: el selector de fps son
*actualizaciones* por segundo, y el caudal es `fps × 4`. Como generar un QR
cuesta 15,1 ms, cuatro celdas son ~60 ms por actualización: por eso la rejilla se
capa a 12 act/s (48 cuadros/s) y no a 15.

Las celdas que falten se dejan en blanco. Un hueco no rompe nada: el receptor
simplemente recibe tres cuadros en esa pasada y el fountain code no depende de
que lleguen todos.

### El sonido va en el receptor, no en el enlace

Apuntar una cámara a una pantalla es una tarea a ciegas: el progreso está en el
teléfono, que queda de espaldas. Tres sonidos resuelven eso sin abrir el
micrófono —la app no pide ese permiso— ni gastar un byte del canal óptico:

| Sonido | Cuándo | Qué informa |
|---|---|---|
| latido | cada bloque aceptado, máx. 4/s | si se calla, se perdió el encuadre |
| sincronizado | al leer un manifiesto | ya hay sesión, nombre y tamaño |
| completo | al verificar el SHA-256 | terminó |

El latido está frenado a 240 ms: a 48 cuadros/s, uno por cuadro sería un zumbido.
El contexto de audio es `sonification` con foco `none`, así que se mezcla con la
música del usuario en vez de pausarla. Los WAV son cortos y suaves (12–330 ms) y
se regeneran con `python tools/generar_audio.py`. Si el audio falla, la
transferencia sigue: el sonido es una ayuda, no un requisito.

### La vista previa no abre el archivo

Al terminar, la pantalla de resultado muestra una miniatura de lo recibido. El
tipo se decide por los **bytes de cabecera** y solo después por la extensión: un
PNG renombrado a `.pdf` se sigue viendo como imagen. Las dimensiones se leen de
la cabecera (IHDR, SOF de JPEG, descriptor GIF, BMP, WEBP) sin decodificar la
imagen: medir una foto de 48 MP para escribir "8000 × 6000" costaría unos 190 MB
de RGBA.

La miniatura se decodifica a 1080 px de ancho como mucho; al tocarla se abre un
`InteractiveViewer` con el original, con pellizco y arrastre. Texto → primeras
líneas en monoespaciado; PDF, video y audio → icono y explicación, con el botón
Compartir como salida. Nada de esto abre la app de otro: es una vista previa, no
un visor de formatos.

## Estructura

```
packages/tj_core/        protocolo puro en Dart (sin Flutter)
  lib/src/frame.dart         formato binario versionado
  lib/src/fountain.dart      LT codes + decodificador peeling
  lib/src/fountain_rng.dart  splitmix64 y solitón robusto
  lib/src/session.dart       archivo → cuadros → archivo
  lib/src/crypto.dart        AES-256-GCM, PBKDF2
  lib/src/compress.dart      deflate condicional
  lib/src/qr_profile.dart    perfil QR, tabla de capacidad
  tool/                      volcado, PNG mínimo y verificación cruzada

apps/tj_convert/         escritorio Windows: seleccionar archivo y emitir
apps/tj_traductor/       móvil: cámara, decodificar, guardar
  lib/state/audio.dart         latido, sincronizado y fin (playback local)
  lib/state/tipo_archivo.dart  tipo y dimensiones desde la cabecera
  assets/audio/                WAV generados, no versionados a mano

tools/verificar_pngs.py  contrasta con zxing-cpp los PNG de las pruebas
tools/generar_audio.py   regenera los tres WAV de realimentación
```

## Rendimiento medido

| Concepto | Valor |
|---|---|
| Generación de cuadro + QR | 15,1 ms |
| Cuadro v25-L | 1.273 B de payload, 1.218 B útiles |
| Un QR a 12 fps | 12,9 KB/s |
| Rejilla 2×2 a 12 act/s | 48 cuadros/s → **58 KB/s teóricos** |
| Foto 3 MB, un QR | ~4 min |
| Foto 3 MB, rejilla | ~1 min (si la cámara sostiene 48 cuadros/s) |
| Voz 30 s (300 KB) | ~25 s |
| Video 1 min (50 MB) | ~60 min — no viable |

La fila de la rejilla es un techo aritmético, no una medición de teléfono: está
probado que MLKit lee los cuatro QR en una captura, pero el caudal real dependerá
de cuántas capturas por segundo sostenga el teléfono. En un equipo de 2017 ese es
el número que hay que medir con la prueba manual.

El techo no es el protocolo, es la física: 1 bit por módulo. El perfil `chroma`
(3 bits por módulo con paleta RGB calibrada) está medido en simulación y da
**3,0x**, pero exige control de balance de blancos y choca con el submuestreo de
croma 4:2:0 de las cámaras de teléfono.

## Seguridad

- AES-256-GCM con PBKDF2-SHA256 a 100.000 iteraciones.
- El SHA-256 del archivo viaja en el manifiesto: una transferencia corrupta
  falla en vez de entregar bytes silenciosamente malos.
- **Advertencia honesta**: si la contraseña viaja por el mismo canal óptico,
  cifrar no protege la transferencia, solo el medio guardado. Para el canal hace
  falta un intercambio de llaves aparte (ECDH + confirmación SAS).
- **Un QR ajeno no lleva a ninguna parte**: los esquemas que ponen una URL en el
  código (el caso de QrTransfer.io y de casi todo el "escanea para abrir") son
  vulnerables al adhesivo pegado encima del QR real. Aquí el código son bytes con
  un `sessionId` propio: si no coincide con el manifiesto, se descarta. No hay
  dominio que suplantar.

## Licencia

[Apache License 2.0](LICENSE).
