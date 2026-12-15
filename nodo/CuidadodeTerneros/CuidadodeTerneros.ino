// =========================================================================
// NODO DE TELEMETRÍA - TERNERERA (MoncoDairy)
//   config.h          -> Wi-Fi, Firebase, nodo y QUÉ SENSORES ESTÁN CONECTADOS
//   sensores.h        -> drivers de sensores (interfaz común SensorNodo)
//   buffer_offline.h  -> lecturas guardadas en la flash cuando no hay internet
// Este archivo solo coordina: leer sensores -> enviar o guardar -> reenviar.
// =========================================================================
#if defined(ESP8266)
  #include <ESP8266WiFi.h>
#elif defined(ESP32)
  #include <WiFi.h>
#endif
#include <Firebase_ESP_Client.h>
#if defined(ESP8266)
  #include <ESP8266mDNS.h>
#endif
#include <ArduinoOTA.h>
#include <time.h>

#include "config.h"
#include "sensores.h"
#include "buffer_offline.h"

#define ARCHIVO_RELOJ "/reloj.bin"

// El ESP8266 tiene una sola entrada analogica: dos sensores no pueden compartir el mismo pin.
static_assert(!(USAR_HUMEDAD_SUELO && USAR_LDR && SUELO_PIN == LDR_PIN),
              "El sensor de suelo y el LDR usan el mismo pin analogico: desactiva uno o usa un ADC externo");
static_assert(SUELO_RAW_1 != SUELO_RAW_2, "Calibracion del suelo invalida: SUELO_RAW_1 y SUELO_RAW_2 deben ser distintos");

FirebaseData fbdo;
FirebaseAuth auth;
FirebaseConfig config;
BufferOffline buffer;

// ------------------------------------------------------- registro de sensores
SensorNodo *sensores[8];
uint8_t nSensores = 0;

void crearSensores() {
#if USAR_DHT
  sensores[nSensores++] = new SensorDHT(DHT_PIN, DHT_TIPO);
#endif
#if USAR_LDR
  sensores[nSensores++] = new SensorLDR(LDR_PIN, LDR_INVERTIDO);
#endif
#if USAR_HUMEDAD_SUELO
  sensores[nSensores++] = new SensorHumedadSuelo(SUELO_PIN);
#endif
#if USAR_ANALOGICO_EXTRA
  sensores[nSensores++] = new SensorAnalogico("Analogico", ANALOGICO_PIN, ANALOGICO_VARIABLE,
                                              ANALOGICO_ESCALA, ANALOGICO_DESPLAZAMIENTO);
#endif
  for (uint8_t i = 0; i < nSensores; i++) {
    sensores[i]->iniciar();
    Serial.print("[SENSOR] Activo: ");
    Serial.println(sensores[i]->nombre());
  }
}

uint8_t leerSensores(Medicion *out) {
  uint8_t n = 0;
  for (uint8_t i = 0; i < nSensores && n < MAX_MEDICIONES; i++) {
    uint8_t k = sensores[i]->leer(out + n, MAX_MEDICIONES - n);
    if (k == 0) {
      Serial.print("[SENSOR] Sin datos de ");
      Serial.println(sensores[i]->nombre());
    }
    n += k;
  }
  return n;
}

// ------------------------------------------------------------------- hora
uint32_t horaBase = 0;  // última hora válida guardada antes de este arranque
unsigned long arranqueMs = 0;

bool horaSincronizada() { return time(nullptr) > 1700000000UL; }

uint32_t horaActual(uint8_t &flags) {
  if (horaSincronizada()) { flags = 0; return (uint32_t)time(nullptr); }
  if (horaBase > 0) { flags = FLAG_HORA_ESTIMADA; return horaBase + (millis() - arranqueMs) / 1000; }
  flags = FLAG_HORA_DESCONOCIDA;
  return millis() / 1000;
}

void guardarReloj() {
  if (!horaSincronizada()) return;
  File f = LittleFS.open(ARCHIVO_RELOJ, "w");
  if (!f) return;
  uint32_t t = (uint32_t)time(nullptr);
  f.write((uint8_t *)&t, sizeof(t));
  f.close();
}

void cargarReloj() {
  File f = LittleFS.open(ARCHIVO_RELOJ, "r");
  if (f && f.size() == sizeof(uint32_t)) f.read((uint8_t *)&horaBase, sizeof(horaBase));
  if (f) f.close();
}

String isoUtc(uint32_t ts) {
  time_t t = ts;
  struct tm tmv;
  gmtime_r(&t, &tmv);
  char buf[24];
  strftime(buf, sizeof(buf), "%Y-%m-%dT%H:%M:%SZ", &tmv);
  return String(buf);
}

// ---------------------------------------------------------------- diagnostico
const char *textoEstadoWifi(wl_status_t s) {
  switch (s) {
    case WL_CONNECTED: return "CONECTADO";
    case WL_NO_SSID_AVAIL: return "SSID NO ENCONTRADO (red apagada o fuera de alcance)";
    case WL_CONNECT_FAILED: return "FALLO AL CONECTAR (clave incorrecta?)";
    case WL_CONNECTION_LOST: return "CONEXION PERDIDA";
    case WL_DISCONNECTED: return "DESCONECTADO";
    case WL_IDLE_STATUS: return "EN ESPERA";
    default: return "DESCONOCIDO";
  }
}

void mostrarErrorFirebase() {
  Serial.println("[FIREBASE ERROR] ------------------------------");
  Serial.print("  Motivo     : ");
  Serial.println(fbdo.errorReason());
  Serial.print("  Codigo HTTP: ");
  Serial.println(fbdo.httpCode());
  Serial.print("  Wi-Fi      : ");
  Serial.print(textoEstadoWifi(WiFi.status()));
  Serial.print(" (RSSI ");
  Serial.print(WiFi.RSSI());
  Serial.println(" dBm)");
  Serial.print("  Firebase   : ");
  Serial.println(Firebase.ready() ? "listo" : "NO listo");
  Serial.print("  Hora NTP   : ");
  Serial.println(time(nullptr) > 1700000000UL ? "sincronizada" : "SIN sincronizar");
  Serial.print("  Memoria    : ");
  Serial.print(ESP.getFreeHeap());
  Serial.println(" bytes libres");
  Serial.println("-----------------------------------------------");
}

// Informa cuando el Wi-Fi se conecta o se cae, y un resumen cada 60 s.
wl_status_t wifiAnterior = WL_IDLE_STATUS;
unsigned long ultimoEstado = 0;

void vigilarEstado() {
  wl_status_t actual = WiFi.status();
  if (actual != wifiAnterior) {
    if (actual == WL_CONNECTED) {
      Serial.print("[WIFI] Conectado. IP: ");
      Serial.print(WiFi.localIP());
      Serial.print(" | RSSI: ");
      Serial.print(WiFi.RSSI());
      Serial.println(" dBm");
    } else {
      Serial.print("[WIFI ERROR] ");
      Serial.println(textoEstadoWifi(actual));
    }
    wifiAnterior = actual;
  }
  if (millis() - ultimoEstado >= 60000UL) {
    ultimoEstado = millis();
    Serial.print("[ESTADO] Wi-Fi: ");
    Serial.print(actual == WL_CONNECTED ? "OK" : "CAIDO");
    Serial.print(" | Firebase: ");
    Serial.print(Firebase.ready() ? "OK" : "NO listo");
    Serial.print(" | Hora: ");
    Serial.print(time(nullptr) > 1700000000UL ? "OK" : "sin sincronizar");
    Serial.print(" | Pendientes: ");
    Serial.print(buffer.pendientes());
    Serial.print(" | Memoria libre: ");
    Serial.print(ESP.getFreeHeap());
    Serial.println(" B");
  }
}

// ---------------------------------------------------------------- Firebase
// Formato que entiende Django (validar_registro_telemetria):
//   dispositivo, corral_id, timestamp, recibido_ms (hora del servidor), mediciones{clave: valor}
// Con hora conocida la clave es "<segundos>_<nodo>" (PUT): reenviar no duplica.
bool enviarAFirebase(uint32_t ts, uint8_t flags, const Medicion *m, uint8_t n, bool retrasado) {
  bool horaOk = !(flags & FLAG_HORA_DESCONOCIDA);
  FirebaseJson json;
  json.set("dispositivo", NODE_ID);
  json.set("corral_id", CORRAL_ID);
  json.set("recibido_ms/.sv", "timestamp");
  if (horaOk) {
    json.set("timestamp", isoUtc(ts));
    json.set("timestamp_s", (int)ts);
  }
  for (uint8_t i = 0; i < n; i++) {
    const char *clave = claveVariable(m[i].variable);
    if (clave) json.set(String("mediciones/") + clave, m[i].valor);
  }
  json.set("meta/estado", n > 0 ? "VALIDO" : "ERROR_SENSOR");
  json.set("meta/sector", SECTOR);
  json.set("meta/mac", WiFi.macAddress());
  json.set("meta/rssi", WiFi.RSSI());
  if (retrasado) json.set("meta/retrasado", true);
  if (flags & FLAG_HORA_ESTIMADA) json.set("meta/hora_estimada", true);
  if (!horaOk) json.set("meta/hora_desconocida", true);

  // Muestra en el monitor serie exactamente lo que se envia.
  String ruta = horaOk ? "/telemetria/" + String(ts) + "_" + NODE_ID : String("/telemetria");
  String cuerpo;
  json.toString(cuerpo, true);
  Serial.print(retrasado ? "[ENVIO] (reenvio) " : "[ENVIO] ");
  Serial.print(horaOk ? "PUT " : "PUSH ");
  Serial.println(ruta);
  Serial.println(cuerpo);

  if (horaOk) return Firebase.RTDB.setJSON(&fbdo, ruta.c_str(), &json);
  return Firebase.RTDB.pushJSON(&fbdo, "/telemetria", &json);
}

bool hayConexion() { return WiFi.status() == WL_CONNECTED && Firebase.ready(); }

void reenviarPendientes() {
  buffer.vaciarLote();
  for (uint8_t i = 0; i < 5 && hayConexion(); i++) {
    Registro r;
    bool danado;
    if (!buffer.siguiente(r, danado)) break;
    if (danado) {
      Serial.println("[BUFFER] Registro danado, se omite");
      buffer.confirmar();
      continue;
    }
    Medicion m[MAX_MEDICIONES];
    uint8_t n = BufferOffline::aMediciones(r, m);
    if (!enviarAFirebase(r.ts, r.flags, m, n, true)) {
      Serial.print("[BUFFER] Reenvio fallido: ");
      Serial.println(fbdo.errorReason());
      break;  // queda guardado; se reintenta más tarde
    }
    buffer.confirmar();
  }
  buffer.guardarAvance();
  Serial.print("[BUFFER] Pendientes tras reenviar: ");
  Serial.println(buffer.pendientes());
}

// ------------------------------------------------------------ ciclo de lectura
void tomarLectura() {
  Medicion m[MAX_MEDICIONES];
  uint8_t n = leerSensores(m);

  Serial.println("--------------------------------------------------");
  if (n == 0) Serial.println("[ERROR SENSOR] No se obtuvo ninguna medicion: revisa el cableado de los sensores");
  for (uint8_t i = 0; i < n; i++) {
    Serial.print("[LECTURA] ");
    Serial.print(claveVariable(m[i].variable));
    Serial.print(" = ");
    Serial.println(m[i].valor, 2);
  }

  uint8_t flags;
  uint32_t ts = horaActual(flags);

  if (hayConexion()) {
    if (enviarAFirebase(ts, flags, m, n, false)) {
      Serial.println("[FIREBASE EXITO] Datos guardados correctamente");
      return;
    }
    mostrarErrorFirebase();
  } else {
    Serial.println("[RED] Sin conexion: la lectura se guarda en la flash");
  }
  if (n > 0) buffer.guardar(ts, flags, m, n);  // las lecturas vacías (falla de sensor) no se guardan
}

void setup() {
  Serial.begin(115200);
  delay(1000);
  Serial.println("\n\n==================================================");
  Serial.println("   TELEMETRIA TERNERERA - SENSORES MODULARES");
  Serial.println("==================================================");
  arranqueMs = millis();

  if (!LittleFS.begin()) {
    Serial.println("[FS] No se pudo montar LittleFS, formateando...");
    LittleFS.format();
    if (!LittleFS.begin()) Serial.println("[FS] ERROR: sin almacenamiento local (revisa Flash Size / FS)");
  }
  cargarReloj();
  buffer.iniciar();
  crearSensores();

  // Wi-Fi: espera hasta 15 s; el nodo sigue midiendo aunque no conecte.
  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  Serial.print("[WIFI] Conectando a ");
  Serial.println(WIFI_SSID);
  unsigned long t0 = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - t0 < 15000) {
    delay(400);
    Serial.print(".");
  }
  Serial.println(WiFi.status() == WL_CONNECTED ? "\n[WIFI] Conectado" : "\n[WIFI] Sin conexion por ahora");

  configTime(0, 0, "pool.ntp.org", "time.google.com");  // UTC

  config.api_key = API_KEY;
  config.database_url = DATABASE_URL;
  // Seguridad: el nodo inicia sesión con su propia cuenta de Firebase (secrets.h).
  // Las reglas solo dejan escribir telemetría a nodos registrados en /nodos_autorizados
  // (python manage.py configurar_firebase).
  auth.user.email = NODE_EMAIL;
  auth.user.password = NODE_PASSWORD;
  config.timeout.serverResponse = 8000;
  config.timeout.socketConnection = 8000;
#if defined(ESP8266)
  fbdo.setBSSLBufferSize(4096, 1024);
#endif
  Firebase.begin(&config, &auth);
  Firebase.reconnectWiFi(true);
  Serial.println("[FIREBASE] Listo\n");
}

unsigned long ultimaLectura = 0, ultimoReenvio = 0, ultimoReloj = 0;

// Actualización remota del firmware por la red local (Arduino IDE -> Puerto de red).
bool otaIniciado = false;
void atenderOTA() {
  if (WiFi.status() != WL_CONNECTED) return;
  if (!otaIniciado) {
    ArduinoOTA.setHostname(NODE_ID);
    ArduinoOTA.setPassword(OTA_PASSWORD);
    ArduinoOTA.onStart([]() { buffer.vaciarLote(); });  // no perder lecturas en RAM
    ArduinoOTA.begin();
    otaIniciado = true;
    Serial.println("[OTA] Listo para recibir firmware por la red");
  }
  ArduinoOTA.handle();
}

void loop() {
  atenderOTA();
  vigilarEstado();
  unsigned long ahora = millis();

  if (ultimaLectura == 0 || ahora - ultimaLectura >= INTERVALO_LECTURA_MS) {
    ultimaLectura = ahora;
    tomarLectura();
  }
  if (buffer.pendientes() > 0 && hayConexion() && ahora - ultimoReenvio >= INTERVALO_REENVIO_MS) {
    ultimoReenvio = ahora;
    reenviarPendientes();
  }
  if (horaSincronizada() && ahora - ultimoReloj >= INTERVALO_RELOJ_MS) {
    ultimoReloj = ahora;
    guardarReloj();
  }
  delay(50);
}
