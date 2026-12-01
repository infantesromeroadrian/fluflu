# Privacidad de FluFlu

Actualizada el 1 de diciembre de 2026 para la descarga directa 1.0.1 y el nuevo build de la Mac App Store 1.0.0.

## Tu voz y tu texto

Al iniciar un dictado, FluFlu prepara el micrófono. Espera a que aparezca **Escuchando** antes de hablar.
El motor de voz de Apple reconoce el audio en este Mac. FluFlu procesa el audio en memoria y no conserva
grabaciones ni un historial de dictados. Puedes usar el dictado sin una cuenta ni una clave de API.

Si activas la recuperación de errores de limpieza, FluFlu conserva temporalmente la transcripción en
memoria. Puedes reintentar la limpieza, usar el original o descartarlo. Al salir de la app se descarta
el dictado pendiente. Las copias ya entregadas al portapapeles o pegadas en otra app tienen su propio ciclo de vida.

## Limpieza opcional con Ollama

FluFlu puede enviar el texto reconocido, tu vocabulario, el nombre del modelo y las instrucciones de
limpieza al servidor que elijas en Ajustes. El audio permanece en el Mac.

- **Ollama Cloud.** El destinatario es `https://ollama.com`. Tu clave de API autentica la solicitud
  por HTTPS. La clave vive en el llavero de macOS, en una entrada distinta para cada edición de FluFlu.
  [Privacidad de Ollama](https://ollama.com/privacy).
- **Servidor personalizado.** Su operador recibe esos mismos datos de limpieza. FluFlu usa la URL
  configurada y reserva la clave de Ollama Cloud para la conexión oficial. HTTPS cifra la conexión.
  Si eliges HTTP, el texto viaja sin cifrado de transporte.
- **Servidor en este Mac.** Un destino de bucle local como `localhost` puede procesar la petición
  sin permiso de envío remoto. El tratamiento posterior depende del servidor instalado.

Para cada destino remoto, la bienvenida o *Ajustes → Limpieza del texto* muestra el origen que autorizas.
El permiso cubre el protocolo, el nombre del servidor y el puerto. Un destino nuevo requiere su propio
consentimiento. Al actualizar desde una versión con permiso genérico, debes confirmar el destino antes del
siguiente envío. Cada reintento comprueba el permiso vigente. FluFlu rechaza las redirecciones.

## El portapapeles

- **Mac App Store.** FluFlu sustituye el contenido del portapapeles por la transcripción. Elige un campo
  y pulsa **⌘V**. Pegar no borra el texto. Para retirarlo, copia otro contenido.
- **Descarga directa.** FluFlu pone el texto en el portapapeles y envía el atajo de pegado a la aplicación
  donde iniciaste el dictado. Intenta restaurar los elementos anteriores, incluidos sus formatos, si el
  portapapeles sigue siendo suyo. Omite las copias anteriores marcadas como confidenciales o transitorias.

Ambas ediciones limitan la copia a este Mac para excluirla del Portapapeles Universal. También marcan el
dictado como confidencial y transitorio para que los gestores de historial que respetan estas indicaciones
lo omitan. Otras aplicaciones con acceso al portapapeles pueden leer el texto mientras siga allí.

## Permisos y datos locales

Ambas ediciones piden acceso al micrófono. La descarga directa también necesita Accesibilidad para su atajo
y el pegado automático. La tienda registra el atajo en macOS, sin solicitar Monitorización de entrada,
Accesibilidad ni permiso para enviar pulsaciones de teclado. Puedes retirar permisos en
*Ajustes del Sistema → Privacidad y seguridad*.

El idioma, micrófono, atajos, vocabulario y destinos consentidos se guardan en tus preferencias.
El registro local de diagnóstico contiene fases, tiempos, información del dispositivo y recuentos de
caracteres. FluFlu no incluye el dictado ni la clave en ese registro. No hay cuentas ni servidores de
FluFlu, analítica, publicidad ni rastreo.

## Retirar el consentimiento y eliminar los datos

- En *Ajustes → Limpieza del texto*, selecciona el destino y desmarca su permiso de envío. Repite esta
  operación para cada destino cuyo permiso quieras retirar.
- Para eliminar la clave, selecciona Ollama Cloud, deja vacío el campo de clave y guárdalo.
  También puedes revocarla en tu cuenta. [Claves de Ollama](https://ollama.com/settings/keys).
- Para borrar los datos al desinstalar, cierra la app y elimina también la entrada del llavero del canal
  que usabas. En la descarga directa, el servicio es `com.adrianinfantes.FluFlu`, las preferencias se
  eliminan con `defaults delete com.adrianinfantes.FluFlu` y los registros están en `~/Library/Logs/FluFlu`.
  En la tienda, el servicio es `com.adrianinfantes.FluFlu.AppStore` y las preferencias y los registros
  están en `~/Library/Containers/com.adrianinfantes.FluFlu.AppStore`.

## Contacto

Puedes enviar consultas generales sobre privacidad en el repositorio público. Evita adjuntar dictados o claves.
[Soporte de FluFlu](https://github.com/infantesromeroadrian/fluflu/issues).
