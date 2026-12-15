# MoncoDairy Sense (Flutter)

App de monitoreo de corrales de terneros. Offline-First: la interfaz siempre lee la base
local del teléfono (SQLite) y se sincroniza con Django cada 30 s cuando hay red.

## 1. Abrir el proyecto en Android Studio
Abre la carpeta **`Flutter`** (no la raíz del repositorio). Si abres la raíz, Android Studio no
vincula el proyecto Gradle de `Flutter/android` y marca `build.gradle.kts` con errores
"Unresolved reference" aunque el proyecto compile bien con `flutter build`.
Después: **File → Sync Project with Gradle Files**.

## 2. Configuración local
```bash
copy config\dev.example.json config\dev.json   # y edita los valores
flutter pub get
flutter run --dart-define-from-file=config/dev.json
```
- `API_BASE_URL`: `http://10.0.2.2:8000` en el emulador; en un celular real, la IP del PC en la
  misma red Wi-Fi (por ejemplo `http://192.168.1.50:8000`).

## 3. Ingreso con Google vía Firebase Authentication (primer ingreso)
Flujo: Google → Firebase Auth (en la app) → Django verifica el token de Firebase y que el correo
esté autorizado y activo en la tabla `usuario` de Django → JWT con el rol. Después, PIN local.

En la consola de Firebase, proyecto `moncopulli-bef38` (Moncopulli):
1. **Authentication → Método de acceso → Google → Habilitar** (elige el correo de asistencia) → Guardar.
2. **Configuración del proyecto → Tus apps**: si no existe, agrega una app **Android** con el paquete
   `cl.moncodairy.moncodairy_sense`.
3. En esa app, **Agregar huella digital** con el SHA-1 de la llave de depuración de cada PC que compile
   (`keytool -list -v -keystore %USERPROFILE%\.android\debug.keystore -alias androiddebugkey -storepass android`).
4. Descarga **google-services.json** y cópialo en `Flutter/android/app/` (descárgalo de nuevo si agregas SHA-1).

### Correos autorizados (en Django)
La lista de correos y sus roles vive en la base de Django (tabla `usuario`), no en Firebase. El primer
administrador se crea con un comando, desde la carpeta `django`:
```bash
python manage.py autorizar_correo ana@gmail.com --nombre "Ana Pérez" --rol ADMINISTRADOR
python manage.py autorizar_correo ana@gmail.com --desactivar
```
Después el administrador agrega y quita usuarios desde la app (**Ajustes → Usuarios**).
Roles: ADMINISTRADOR, VETERINARIO, PARTERO, TERNERERO, LECHERO.

## 4. Django para la demo
```bash
python manage.py runserver 0.0.0.0:8000
```
En `.env`: `ALLOWED_HOSTS=localhost,127.0.0.1,10.0.2.2,<IP-del-PC>`. Django necesita las credenciales
de Firebase (`serviceAccountKey.json`, en la carpeta `django`) para leer la telemetría de Firebase.
Permite el puerto 8000 en el Firewall de Windows para que el celular llegue al PC.

## 5. Alertas
- Los índices de salud se calculan en el teléfono (`lib/core/indices.dart`).
- Alertas activas: franja fija en todas las pestañas + pantalla **Avisos**.
- Nivel Riesgo/Peligro o nodo sin reportar (> 10 min): notificación del teléfono.
- Con la app cerrada, una tarea de WorkManager sincroniza y revisa alertas cada ~15 min
  (Android puede retrasarla para ahorrar batería).

## Estructura
- `lib/core`    → tema, configuración, ingreso (Google + PIN), índices de salud
- `lib/data`    → base local, sincronización, alertas/notificaciones, tarea en segundo plano
- `lib/models`  → Corral (mediciones genéricas), Sensor, Aviso
- `lib/screens` → Login, Corrales, Detalle corral/sensor, Avisos, Sensores, Historial
- `lib/widgets` → componentes reutilizables (panel de índices, banners)

## 6. Versión de producción (release)
```bash
flutter build apk --release --dart-define=API_BASE_URL=https://<dominio-del-servidor>
# o, con comprobaciones (HTTPS, llave de publicacion, google-services.json):
.\tool\build_release.ps1 -ApiBaseUrl https://<dominio-del-servidor>
```
- **Solo HTTPS:** el tráfico HTTP sin cifrar se permite únicamente en compilaciones de depuración
  (`android/app/src/debug/AndroidManifest.xml`), para la demo con Django en el PC.
- **Firma:** la release se firma con la llave de publicación `android/moncodairy-upload.jks`, cuyas
  contraseñas están en `android/key.properties`. Ninguno de los dos se sube al repositorio.
  **Respáldalos en un lugar seguro:** sin esa llave no se pueden publicar actualizaciones de la app.
  Sus huellas SHA-1 y SHA-256 ya están registradas en Firebase. En un PC sin esos archivos, la release
  se firma con la llave de depuración.
- **Corrales simulados:** en release se muestran solo los corrales con nodos reales.
  Para una demo en release: `--dart-define=MOSTRAR_SIMULADOS=true`.
- `google-services.json` no se versiona: descárgalo de la consola de Firebase (proyecto `moncopulli-bef38`).
