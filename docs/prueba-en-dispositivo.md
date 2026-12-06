# Prueba en dispositivo

Protocolo para validar TJ-CORE de punta a punta con un teléfono real.

## 1. Requisitos

- Teléfono Android 7.0+ con depuración USB activada
  (Ajustes → Acerca del teléfono → tocar 7 veces "Número de compilación",
  luego Opciones de desarrollador → Depuración USB).
- Cable de datos, no solo de carga.
- El teléfono y la computadora a 30–50 cm.

## 2. Instalar

APKs ya compilados en `apps\tj_traductor\build\app\outputs\flutter-apk\`:

| Archivo | Cuándo usarlo |
|---|---|
| `app-arm64-v8a-release.apk` (23,5 MB) | teléfonos de 2017 en adelante — el caso normal |
| `app-armeabi-v7a-release.apk` (19,4 MB) | teléfonos de 32 bits, muy antiguos |
| `app-x86_64-release.apk` (25,8 MB) | emulador |
| `app-release.apk` (63,7 MB) | universal, si no sabes cuál es el tuyo |

Los cuatro son la misma app; cambia el versionCode que les asigna Flutter
(universal 2001, armeabi 3001, arm64 4001, x86_64 6001). El registro de
diagnóstico informa la base (2001) y el ABI del teléfono, así que con el `.txt`
basta para saber qué APK está instalado: base + desplazamiento del ABI.

```bash
adb devices                       # debe aparecer tu teléfono
adb install -r apps\tj_traductor\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

Si `adb devices` sale vacío, en el teléfono hay que aceptar el diálogo
"¿Permitir depuración USB?" que aparece al conectar.

También se puede instalar sin cable: copiar el `.apk` al teléfono por USB en
modo almacenamiento, abrirlo desde el gestor de archivos y permitir
"Instalar apps desconocidas" para esa aplicación.

### Permisos del APK (verificado)

```
uses-permission: android.permission.CAMERA
uses-permission: com.tjcore.tj_traductor.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION
```

El segundo lo declara la propia app y es de nivel `signature`: lo añade AndroidX
para que solo ella pueda registrar receptores dinámicos no exportados. Ninguna
otra aplicación puede obtenerlo y no da acceso a red, cámara ni almacenamiento.

No hay `INTERNET` ni `ACCESS_NETWORK_STATE`. Los inyectaba
`com.google.android.datatransport` (telemetría de MLKit, dependencia transitiva
de `mobile_scanner`) y fueron eliminados con `tools:node="remove"`.
**La app no tiene permiso para abrir un socket.** Se puede confirmar en el
teléfono con cualquier inspector de permisos.

## 3. Primera prueba: archivo pequeño y sin cifrar

Antes de complicarla, valida el canal óptico puro.

1. En la computadora: `tj_convert.exe`, seleccionar un archivo de ~10 KB.
2. Velocidad **6 fps**. Densidad **v20**.
3. Sin contraseña.
4. **Iniciar emisión.**
5. En el teléfono: abrir TJ-Traductor y apuntar al código.

Qué debe pasar:

| Señal | Significado |
|---|---|
| El recuadro se pone turquesa | se sincronizó un manifiesto |
| Aparece el nombre del archivo | el manifiesto se leyó completo |
| El porcentaje sube de forma monótona | los símbolos entran |
| Suena un latido cada 240 ms | los bloques se están aceptando |
| Barra al 100% y pantalla de resultado | cerrado |

**Verifica que el código de sesión del teléfono coincida con el de la
computadora.** Si no coincide, está leyendo otra emisión.

### Variante: rejilla 2×2

Cuando esta prueba funcione, repetirla con **Códigos a la vez: 4**. Es la misma
transferencia, pero cada imagen lleva cuatro cuadros y el caudal se multiplica.

1. **Maximiza la ventana del emisor.** El panel de configuración calcula los
   píxeles por módulo con el tamaño real de la ventana y avisa en ámbar si no
   llega a 4. En una pantalla de 1920×1080 maximizada da exactamente 4.
2. Emitir. El teléfono debe mostrar **"4 códigos en el encuadre"** bajo el
   recuadro. Si muestra 1 o 2, hay que acercarse o ampliar la ventana.
3. La velocidad pasa a llamarse *actualizaciones por segundo*: 12 act/s son 48
   cuadros/s. Si el equipo no sostiene el ritmo, bajar a 8.

El latido y este contador son los dos datos que evitan probar a ciegas.

## 4. Segunda prueba: pérdida de cuadros

Es la propiedad que justifica todo el diseño.

1. Empezar la transferencia.
2. A mitad de camino, **tapar la cámara 2 segundos**.
3. Destapar.

Debe seguir exactamente donde iba, sin reiniciar. Eso son los fountain codes.

## 5. Tercera prueba: cifrado

1. Emitir con contraseña.
2. Escanear hasta el 100%.
3. El teléfono pide la contraseña.
4. Escribirla mal a propósito → debe avisar y **volver a pedirla sin perder
   los datos ya recibidos**.
5. Escribirla bien → archivo guardado en el almacenamiento externo de la app
   (`Android/data/com.tjcore.tj_traductor/files/TJ-Traductor/`). La ruta exacta
   aparece en la pantalla de resultado, junto a una **miniatura** del archivo
   —imagen, dimensiones o primeras líneas de texto— y al botón **Compartir
   archivo**, que lo manda a WhatsApp, correo o Drive sin buscar carpetas.

## 6. Cuarta prueba: el techo

Archivo de 1 MB. Cronometrar. Contraste con la teoría:

| Config | Teórico |
|---|---|
| v20 · 6 fps | 4,7 KB/s → ~3,5 min |
| v25 · 12 fps | 12,9 KB/s → ~1,3 min |
| v25 · 15 fps | 16,1 KB/s → ~1 min |
| v25 · rejilla 2×2 · 12 act/s | 58 KB/s → ~18 s |

La última fila es aritmética, no una medición: 48 cuadros/s × 1.218 B. El número
real depende de cuántas capturas por segundo sostenga el teléfono; por eso hay
que cronometrarlo. Si el teléfono analiza 10 capturas/s en vez de 12, serán
~48 KB/s, no 58.

Si mides mucho menos, el cuello es la cámara (autofoco, exposición, brillo) y
no el protocolo.

## 7. Si no engancha

| Síntoma | Causa probable | Arreglo |
|---|---|---|
| Nunca se sincroniza | reflejo en la pantalla | inclinar el monitor, bajar brillo al 80% |
| Se sincroniza y pierde | autofoco cazando | tocar la pantalla del teléfono para fijar foco |
| Bandas oscuras en el QR | PWM de pantalla vs. obturador | bajar a 6 fps |
| Sube a trompicones | CPU del emisor | cerrar otras apps; el isolate ya está separado |
| Llega a 99% y no cierra | falta un bloque | dejar apuntando: el ciclo se repite solo |
| Solo veo 1 código con rejilla | ventana pequeña o demasiado lejos | maximizar el emisor; acercarse hasta leer "4 códigos" |
| El latido se corta | se perdió el encuadre | recentrar; el progreso no se pierde, se retoma |
| No suena nada | avisos silenciados | tocar el altavoz en la barra superior |

## 8. Cuando algo falla: el botón de diagnóstico

La barra superior del escáner tiene un icono de **insecto**. Abre el registro de
la sesión con tres acciones:

| Acción | Para qué |
|---|---|
| **Copiar** | pega el registro en un chat tal cual |
| **Compartir** | manda el `.txt` por WhatsApp, Telegram, correo o Drive |
| **Actualizar** | relee el registro sin cerrar la hoja |

El registro incluye el modelo de teléfono, la versión de Android, el ABI, la
resolución y densidad de pantalla, cada manifiesto leído, el progreso cada 10%,
los fallos de cámara y cualquier excepción con su traza. **No incluye la
contraseña ni el contenido del archivo.** Los cuadros descartados se cuentan, no
se listan uno por uno: a 12 fps serían cientos de líneas por minuto.

También hay un acceso directo en la pantalla de error de cámara y en la de error
de guardado, que es donde uno se pregunta qué mandarle al que le pasó el archivo.

Verificado en el emulador: `demo/android_diagnostico.png` (la hoja abierta) y
`demo/android_compartir.png` (la hoja del sistema con el `.txt` adjunto).

### Qué reportar si falla

- El archivo `.txt` del diagnóstico (es lo que ahorra las veinte preguntas).
- Si el recuadro llegó a ponerse turquesa (¿se leyó un manifiesto?).
- Porcentaje máximo alcanzado.
- Configuración de fps y versión de QR usada en el equipo.
- Si el teléfono es OLED o LCD, y si la pantalla del equipo es mate o brillante.

## 9. Pruebas automáticas, antes de la prueba manual

Con el teléfono conectado hay tres pruebas que se ejecutan solas y no dependen de
apuntar bien la cámara: le entregan a MLKit cuadros ya renderizados y comparan
los bytes de vuelta con los originales.

```bash
cd apps\tj_traductor

# 5 segundos: manifiesto y primeros símbolos
flutter test integration_test\manifiesto_test.dart -d <dispositivo>

# ~15 segundos: ciclo completo, sin cifrar y con AES-GCM
flutter test integration_test\canal_optico_test.dart -d <dispositivo>

# ~6 segundos: la rejilla 2×2, cuatro QR en una sola captura
flutter test integration_test\rejilla_test.dart -d <dispositivo>
```

La de rejilla imprime los píxeles por módulo de cada tamaño de pantalla. A
1920×1080 debe decir `4 px/módulo · MLKit devolvió 4 de 4`; a 1280×720 da 2
px/módulo y solo 2 de 4, que es el motivo del aviso en el emisor.

Si estas pasan y la prueba manual no, el problema está en la física del montaje
(distancia, reflejo, foco, brillo) y no en el protocolo. Es la forma más rápida
de saber de qué lado está el fallo.
