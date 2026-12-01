# FluFlu

Dictado push-to-talk nativo para macOS, pensado como sustituto de Wispr Flow sin suscripción.
Mantén pulsado el atajo, espera a ver **Escuchando**, habla y suéltalo. La descarga directa pega el texto
en la app donde empezaste. La edición de la Mac App Store lo copia en este Mac para que lo pegues con ⌘V.

Licencia [MIT](LICENSE). Versión para Linux (Hyprland): [fluflu-linux](https://github.com/infantesromeroadrian/fluflu-linux).

## Instalar

El dictado funciona en macOS 26 o superior sin cuenta ni clave. Para usar la limpieza opcional con
Ollama Cloud necesitas tu propia cuenta y clave de API. [Planes de Ollama](https://ollama.com/pricing).

Para instalar la descarga directa desde GitHub, sigue estos pasos.

1. Descarga `FluFlu-<versión>.dmg` de la [última versión](https://github.com/infantesromeroadrian/fluflu/releases/latest).
   Opcional: comprueba que `shasum -a 256 FluFlu-<versión>.dmg` coincide con el `.sha256` publicado al lado.
2. Abre el `.dmg` y arrastra **FluFlu** a **Aplicaciones**.
3. Abre FluFlu desde Aplicaciones. La app está firmada con Developer ID y notarizada por Apple; macOS solo
   pide confirmar que quieres abrir una app descargada de internet.
4. La ventana de bienvenida te guía por los permisos de **Micrófono** y **Accesibilidad**, la **clave de
   Ollama Cloud** (enlace para crearla en https://ollama.com/settings/keys) y el **consentimiento** para enviar
   el texto a Ollama Cloud. Puedes volver a abrirla desde el menú: *Bienvenida y permisos…*.
5. En cualquier app: mantén pulsada **Opción derecha**, espera a **Escuchando**, habla y suéltala. Un toque para dictar sin
   sujetar la tecla; otro toque lo termina. Idioma, micrófono, tecla y vocabulario se cambian en *Ajustes…*.

En la Mac App Store el atajo inicial es **⌃⌥Espacio**. Concede acceso al micrófono en la bienvenida.
Cuando veas **Copiado al portapapeles**, coloca el cursor donde quieras y pulsa **⌘V**.

## Privacidad

- El motor de voz de Apple reconoce el audio en este Mac. FluFlu mantiene el audio en memoria durante el dictado.
- Para limpiar con un servidor remoto, acepta el destino indicado en la bienvenida o en *Ajustes → Limpieza del texto*.
  Cada permiso corresponde al protocolo, servidor y puerto. Si actualizas desde el permiso genérico anterior, tendrás
  que confirmar el destino. Un servidor en este mismo Mac (por ejemplo `localhost`) funciona sin ese permiso.
- El servidor autorizado recibe el texto reconocido, el vocabulario que hayas configurado, el modelo y las instrucciones
  de limpieza. Ollama Cloud usa HTTPS y tu propia clave. Con una URL personalizada eliges el servidor y el
  transporte. FluFlu rechaza las redirecciones y reserva la clave del llavero para la cuenta oficial en
  `https://ollama.com`. Sin permiso remoto, el modo automático entrega la transcripción local.
- El portapapeles se limita al Mac y marca el dictado como contenido transitorio y confidencial. La edición de la tienda
  sustituye la copia anterior y conserva el texto hasta que otra copia lo sustituye, incluso después de pulsar ⌘V.
  En la descarga directa, FluFlu intenta restaurar el contenido anterior tras pegar si nadie ha copiado otra cosa.
  Las copias anteriores marcadas como confidenciales o transitorias se dejan caducar.
- FluFlu carece de servidor propio, analítica y telemetría. El registro local incluye fases, tiempos, dispositivo y
  recuento de caracteres. Puedes retirar el consentimiento de cada destino en Ajustes.
  [Política de privacidad](PRIVACY.md).

## Desinstalar

1. Sal de FluFlu desde su menú y arrastra la app de Aplicaciones a la Papelera.
2. Opcional, para no dejar rastro: borra la entrada `com.adrianinfantes.FluFlu` en *Acceso a Llaveros*
   (la clave de Ollama),
   ejecuta `defaults delete com.adrianinfantes.FluFlu`, elimina `~/Library/Logs/FluFlu` y quita FluFlu de
   *Ajustes del Sistema → Privacidad y seguridad → Micrófono / Accesibilidad*.

---

# Desarrollo

## Cómo funciona

1. **Tecla de dictado** (Opción derecha en la descarga directa y ⌃⌥Espacio en la tienda, cambiable en Ajustes) con dos gestos: mantener pulsada dicta hasta soltar; un toque deja el dictado fijo con las manos libres y otro toque lo termina. No hay doble pulsación, para no chocar con el doble toque de Opción de otras apps (Claude Desktop). La descarga directa usa un tap de CGEvent. La tienda registra el atajo con `RegisterEventHotKey`.
2. **Captura** del micrófono con `AVCaptureSession`, que respeta el micrófono elegido en Ajustes (`AVAudioEngine` sigue siempre la entrada por defecto del sistema, y un auricular Bluetooth que se vuelve predeterminado deja los dictados vacíos).
3. **Transcripción on-device** con `SpeechAnalyzer` + `SpeechTranscriber` de Apple (macOS 26+). El audio no sale del Mac.
4. **Limpieza opcional** del texto con un modelo de Ollama (Cloud o local): muletillas, puntuación, nombres propios del vocabulario.
5. **Entrega.** En la tienda se copia el resultado y el usuario pulsa ⌘V. La descarga directa lo pega en el proceso original vía portapapeles y ⌘V dirigido por PID. Se comprueba su identidad
   (fecha de arranque y bundle cuando está disponible) antes del despacho; nunca se vuelve a envío global.
   La restauración del portapapeles depende de que siga siendo la última copia y del contenido anterior. No se garantiza un campo concreto ni confirmación de recepción.

La salida de Ollama siempre pasa comprobaciones deterministas de cifras (orden y cantidad), negaciones,
rutas, URLs, identificadores y pérdida importante de texto. Admiten puntuación, mayúsculas en prosa,
muletillas y vocabulario autorizado. La conversión numérica admite cardinales españoles hasta 99
(«dieciséis» ↔ «16», «treinta y dos» ↔ «32»), además de «cien» y «mil» aislados y las formas inglesas
simples ya admitidas. «Un/una» solo equivale a 1 ante «unidad» o dentro de una decena compuesta;
no se convierten artículos en cifras de forma general. Las magnitudes y combinaciones reconocidas
fuera de esa gramática, como «dos mil», deben conservar su expresión literal. Se mantienen signos,
porcentajes, orden y repeticiones. Son comprobaciones acotadas, no un parser de todos los numerales e
idiomas ni una prueba de equivalencia semántica: todavía pueden rechazar cambios válidos.

En *Ajustes → Limpieza del texto*, **Decidir qué hacer si la limpieza falla** está desactivado por defecto:
la app entrega el original por el canal habitual. Al activarlo, el original queda solo en memoria
y el panel flotante muestra el motivo concreto y las acciones **Reintentar limpieza**, **Pegar original**
(**Copiar original** en la tienda) y **Descartar**, también disponibles en el menú. Los botones no activan FluFlu ni cambian el destino.
Cada reintento consulta el endpoint y consentimiento vigentes. No puede empezar otro dictado hasta
resolver el pendiente; cerrar la app lo descarta. En la descarga directa, si cambia de aplicación, el panel indica que debe volver
al destino original antes de reintentar o pegar. Nunca se envía el pendiente a otra aplicación.
La tienda deja elegir dónde pegar la copia. **Cancelar dictado** interrumpe captura o procesamiento y conserva un original ya reconocido. Una inserción
iniciada termina su limpieza del portapapeles; si su entrega queda incierta, solo se permite descartar para
no duplicar el texto.

En *Ajustes → Dictado*, **Silenciar la salida mientras grabo** también está desactivado por defecto. Usa
CoreAudio únicamente si el dispositivo ofrece mute escribible; no baja el volumen ni cambia de salida.
Al parar, fallar, cancelar o salir normalmente, restaura solo el mute que puso sobre el mismo dispositivo
(UID). Un cambio manual de mute cede el control. Si cambia la salida, restaura únicamente el dispositivo
anterior todavía conectado y con el mismo UID; no toca la nueva salida.
La restauración hace como máximo dos intentos inmediatos; si no puede completarse, el menú pide comprobar
el sonido. Es best-effort: un driver puede agrupar notificaciones y ocultar intervenciones muy rápidas;
un cierre forzado, SIGKILL o desconexión no permiten garantizar la restauración.

## Requisitos

- macOS 26 o superior (el proyecto se ha creado en macOS 27.2 con Xcode 27).
- Apple Silicon recomendado.
- Para la limpieza en la nube: cuenta de Ollama con clave de API (`ollama signin` o https://ollama.com/settings/keys).

## Compilar e instalar desde el código

```sh
cd FluFlu
xcodebuild -project FluFlu.xcodeproj -scheme FluFlu -configuration Release -destination 'platform=macOS' build
ditto ~/Library/Developer/Xcode/DerivedData/FluFlu-*/Build/Products/Release/FluFlu.app /Applications/FluFlu.app
open /Applications/FluFlu.app --args --enable-launch-at-login
```

El argumento `--enable-launch-at-login` registra la app como elemento de inicio de sesión (`SMAppService`) solo
cuando vive en `/Applications`; después se gestiona con el interruptor *Abrir FluFlu al iniciar sesión* de Ajustes
o desde Ajustes del Sistema > General > Ítems de inicio. La firma es la misma que en desarrollo, así que los
permisos de Accesibilidad y Micrófono y la clave del llavero se conservan.

## Primer arranque desde Xcode

Al ejecutar el esquema `FluFlu` sin preferencias guardadas se abre la misma bienvenida que ve un usuario.
El modelo de voz del idioma se descarga en segundo plano al arrancar; el primer dictado puede tardar unos
segundos más mientras termina. Los atajos se cambian en *Ajustes → Atajos*: pulsa el campo y teclea otra
combinación (⎋ cancela); una tecla sola necesita modificador salvo F1–F19, y las modificadoras solas también valen.

## Publicar una versión

```sh
cd FluFlu
scripts/release.sh --dry-run   # ensayo: firma de desarrollo, sin notarizar
scripts/release.sh             # release: Developer ID + notarización de la app y del .dmg
```

La release necesita en el llavero el certificado *Developer ID Application* del equipo `G2W8J5Z5HS` y un
perfil de notarización (`xcrun notarytool store-credentials FluFlu-notary --apple-id … --team-id G2W8J5Z5HS`).
El script pasa los tests, hace archive y export, notariza y grapa la app, crea y firma el `.dmg`, lo notariza,
lo grapa y monta el DMG definitivo en solo lectura. Comprueba la firma estricta de su app, los tickets
grapados, Gatekeeper y la suma SHA-256. El DMG, la suma y el registro quedan en
`~/Library/Caches/FluFlu/releases/release-<build>/`. Puedes fijar `BUILD_NUMBER` y cambiar `RELEASE_ROOT`
a un directorio absoluto fuera de iCloud. Ejecuta los scripts desde una copia local del código comprobado. La descarga directa usa la versión 1.0.1 del proyecto.

La configuración `AppStore.xcconfig` fija la versión 1.0.0 para el nuevo build de la ficha existente.
La app de la tienda usa App Sandbox, el atajo registrado del sistema y la copia manual, con el bundle
`com.adrianinfantes.FluFlu.AppStore`. El script firma con Apple Distribution, exporta el instalador a
`$RELEASE_ROOT/appstore-<build>/export/` y verifica la identidad, el build, los permisos, las APIs de teclado,
el manifiesto y las firmas dentro del paquete. Usa `--no-upload` para exportar y verificar localmente.

```sh
scripts/release-appstore.sh --validate-only   # tests + archive + .pkg + validación de Apple, sin subir
scripts/release-appstore.sh                   # lo mismo y sube el build a App Store Connect
```

`FluFlu/PrivacyInfo.xcprivacy` declara el uso de `UserDefaults` (motivo `CA92.1`: ajustes de la propia app),
sin rastreo ni datos recogidos; debe coincidir con `PRIVACY.md` y con *App Privacy* en App Store Connect. La ficha y las notas para el revisor están en `AppStore/listing.es.md`.

El icono se genera con `swift scripts/render-icon.swift <salida.png>` y se escala con `sips` a los tamaños de
`AppIcon.appiconset`.

## Estructura

```
FluFlu/FluFlu/
  App/         FluFluApp (MenuBarExtra + Settings)
  Dictation/   DictationPhase + DictationReducer (fases), DictationGesture (mantener / toque para fijar y terminar), DictationController
  Hotkey/      KeyShortcut + KeyLabels (modelo), ShortcutEngine (puro), GlobalShortcutTap (CGEvent tap, Developer ID), SystemHotKeys (hot key del sistema, App Store)
  Audio/       AudioIngress (cola acotada), MicrophoneRecorder
  Speech/      SpeechEngine (contrato), AppleSpeechEngine, AnalyzerInputConverter
  Cleanup/     CleanupPrompt (prompt versionado), OllamaClient, TranscriptCleaner, CleanupGuard, AppleTranscriptCleaner (no se ofrece)
  Insertion/   TextInserter
  Settings/    AppSettings, CleanupEngine, KeychainStore, OllamaEndpoint, LaunchAtLogin
  Diagnostics/ AppLog (Consola + fichero con rotación)
  UI/          MenuBarView, SettingsView, OnboardingView, ShortcutRecorderField, DictationHUD
FluFlu/FluFluTests/   Swift Testing: reducer, gestos de la tecla, atajos (modelo y motor), prompt, parser de respuesta, request, ajustes, bienvenida y consentimiento
FluFlu/scripts/       release.sh (Developer ID + notarización), render-icon.swift
```

## Diagnóstico

Cada paso del dictado queda en `~/Library/Logs/FluFlu/FluFlu.log` (rotación a 2 MB, copia anterior en
`FluFlu.log.1`); el menú de la barra tiene *Abrir registro de diagnóstico*. Los mismos mensajes van al log
unificado, pero los de nivel `info` se pierden al cerrar la app, por eso existe el fichero.

```sh
tail -f ~/Library/Logs/FluFlu/FluFlu.log
/usr/bin/log stream --info --predicate 'subsystem == "com.adrianinfantes.FluFlu"'   # en zsh, `log` a secas es un builtin
```

## Pruebas

```sh
cd FluFlu
xcodebuild -project FluFlu.xcodeproj -scheme FluFlu -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/fluflu-tests-direct -only-testing:FluFluTests \
  PRODUCT_BUNDLE_IDENTIFIER=com.adrianinfantes.FluFlu.Validation.Direct test
xcodebuild -project FluFlu.xcodeproj -scheme FluFlu -configuration Debug -destination 'platform=macOS' \
  -xcconfig AppStore.xcconfig -derivedDataPath /private/tmp/fluflu-tests-store -only-testing:FluFluTests \
  PRODUCT_BUNDLE_IDENTIFIER=com.adrianinfantes.FluFlu.Validation.AppStore test
```

El host DEBUG de XCTest con identidad `.Validation.` arranca con efectos inertes, preferencias aisladas y
sin vistas operativas: no instala atajos, lee claves, registra inicio de sesión, abre el micrófono ni llama
proveedores. Las pruebas del controlador usan efectos inyectados; las de HTTP, `URLProtocol` sintético.
Las pruebas de mute usan dispositivos simulados: pasar la suite no demuestra soporte físico ni del sandbox.
Las builds normales y Release conservan su identidad y arranque; no ejecutar tests con el bundle de la app diaria.

## Decisiones

- **Arranque en caliente, motor intacto**: al abrir, FluFlu carga el modelo de voz (`prepareToAnalyze`) e inicializa la pila de captura sin arrancarla; el micrófono sigue en reposo hasta la pulsación (comprobado con `kAudioDevicePropertyDeviceIsRunningSomewhere`). El permiso del micrófono se consulta sin `requestAccess` cuando ya está concedido. Medido en la variante App Store: micrófono abierto en ~170 ms en el primer dictado (antes 400–800 ms) y ~60 ms en los siguientes (antes ~160 ms). El primer texto en la HUD sigue en ~2 s de mediana porque `SpeechTranscriber` progresivo emite en bloques de ~0,96 s de audio, sin retraso propio de procesado. `DictationTranscriber` da el primer texto ~0,7 s antes, pero en muestras de prueba cambió palabras del texto final; usarlo solo para la vista previa, junto al actual, retrasaba el texto final 0,15–0,35 s. Se descartaron ambas opciones.

- **El gesto se mide con la hora del evento**: `CGEvent.timestamp` viaja hasta `DictationController`, que la convierte al reloj del gesto. Si el hilo principal está ocupado preparando el primer dictado, la suelta se procesa tarde pero sigue contando como toque, no como "mantener". El arranque de `AVCaptureSession` va a su propia cola por el mismo motivo.

- **Sin Python**: todo el pipeline es Swift; evita empaquetado, firma y latencia extra.
- **ASR local, LLM remoto**: Ollama Cloud no ofrece modelos de transcripción; el motor de Apple
  iguala o supera a Whisper en habla limpia y es gratis. Ollama solo ve texto.
- **Fuera de la Mac App Store, con Developer ID**: el permiso de Accesibilidad (tap que consume la tecla y ⌘V simulado) está prohibido dentro del App Sandbox; el soporte técnico de Apple indica Developer ID como única vía. Wispr Flow y Superwhisper se distribuyen igual en Mac. Hardened Runtime activo con un único entitlement: `com.apple.security.device.audio-input`.
- **Consentimiento por destino**: la limpieza comprueba el origen autorizado en cada petición remota, también en los reintentos.
- **CGEvent tap en vez de `NSEvent.addGlobalMonitor`**: el monitor solo observa; el tap puede consumir el atajo. Una modificadora sola como tecla de dictado solo se consume con *Reservar la tecla para FluFlu* activado (lo está por defecto), para que su doble toque no dispare también atajos de otras apps.
- **Prompt versionado** (`cleanup-v1`): un cambio de prompt exige subir la versión para poder atribuir regresiones.

## Pendiente

- WhisperKit o Parakeet como motor alternativo detrás del protocolo `SpeechEngine`.
- Inserción por Accessibility (`AXUIElement`) para no tocar el portapapeles.
- Historial de dictados y atajo para repetir el último.
- Actualizaciones automáticas (Sparkle) e interfaz en inglés.
