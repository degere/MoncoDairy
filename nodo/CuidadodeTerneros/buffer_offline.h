#pragma once
// =========================================================================
// BUFFER OFFLINE EN LA FLASH (LittleFS)
// Guarda lecturas con cualquier combinación de sensores cuando no hay
// conexión, y las entrega en orden para reenviarlas.
// En Arduino IDE elige una Flash Size con FS, ej. "4MB (FS:2MB OTA:~1019KB)".
// =========================================================================
#include <LittleFS.h>
#include "sensores.h"

#define MAX_MEDICIONES 6

#define FLAG_HORA_ESTIMADA    0x01  // hora calculada desde la última hora guardada (sin NTP tras reinicio)
#define FLAG_HORA_DESCONOCIDA 0x02  // sin hora: al reenviar se usa la hora de llegada al servidor

// Registro de 40 bytes, sin campos desalineados (el ESP8266 no tolera accesos desalineados).
struct Registro {
  uint32_t ts;                     // segundos desde 1970 (UTC) o uptime si la hora es desconocida
  uint8_t  flags;
  uint8_t  n;                      // mediciones usadas
  uint8_t  variable[MAX_MEDICIONES];
  int32_t  valor100[MAX_MEDICIONES];  // valor * 100
  uint16_t crc;
};
static_assert(sizeof(Registro) == 40, "Registro debe medir 40 bytes");

class BufferOffline {
 public:
  static constexpr const char *ARCHIVO  = "/lecturas.bin";
  static constexpr const char *TEMP     = "/lecturas.tmp";
  static constexpr const char *ENVIADOS = "/enviados.bin";
  static constexpr float USO_MAX = 0.60f;  // fracción máxima de la flash para el buffer
  static constexpr uint8_t LOTE_RAM = 6;   // lecturas que se juntan antes de escribir (cuida la flash)

  void iniciar() {
    LittleFS.remove("/buffer.bin");  // formato antiguo (solo temp/humedad)
    File f = LittleFS.open(ARCHIVO, "r");
    size_t tam = f ? f.size() : 0;
    if (f) f.close();
    total_ = tam / sizeof(Registro);  // un registro cortado por un corte de luz se ignora
    enviados_ = leerEnviados();
    if (enviados_ > total_) enviados_ = 0;
    Serial.print("[BUFFER] Pendientes al iniciar: ");
    Serial.println(total_ - enviados_);
  }

  uint32_t pendientes() const { return (total_ - enviados_) + nLote_; }

  void guardar(uint32_t ts, uint8_t flags, const Medicion *m, uint8_t n) {
    Registro r;
    memset(&r, 0, sizeof(r));
    r.ts = ts;
    r.flags = flags;
    r.n = min<uint8_t>(n, MAX_MEDICIONES);
    for (uint8_t i = 0; i < r.n; i++) {
      r.variable[i] = m[i].variable;
      r.valor100[i] = (int32_t)lroundf(m[i].valor * 100.0f);
    }
    r.crc = crc16((const uint8_t *)&r, offsetof(Registro, crc));
    lote_[nLote_++] = r;
    Serial.print("[BUFFER] Lectura guardada localmente. Pendientes: ");
    Serial.println(pendientes());
    if (nLote_ >= LOTE_RAM) vaciarLote();
  }

  // Pasa a la flash lo que está en RAM, para que todo quede ordenado en el archivo.
  void vaciarLote() {
    if (nLote_ == 0) return;
    if ((total_ - enviados_) + nLote_ > capacidad()) compactar();
    File f = LittleFS.open(ARCHIVO, "a");
    if (!f) { Serial.println("[BUFFER] ERROR: no se pudo abrir el archivo"); return; }
    size_t quiere = nLote_ * sizeof(Registro);
    size_t escribio = f.write((const uint8_t *)lote_, quiere);
    f.close();
    if (escribio != quiere) {
      Serial.println("[BUFFER] ERROR: escritura incompleta (flash llena?)");
      compactar();
      return;  // el lote queda en RAM y se reintenta
    }
    total_ += nLote_;
    nLote_ = 0;
  }

  // Siguiente registro pendiente (el más antiguo). false si no hay o está dañado.
  bool siguiente(Registro &r, bool &danado) {
    danado = false;
    if (enviados_ >= total_) return false;
    File f = LittleFS.open(ARCHIVO, "r");
    if (!f) return false;
    f.seek(enviados_ * sizeof(Registro));
    size_t n = f.read((uint8_t *)&r, sizeof(Registro));
    f.close();
    danado = n != sizeof(Registro) || r.n > MAX_MEDICIONES ||
             r.crc != crc16((const uint8_t *)&r, offsetof(Registro, crc));
    return true;
  }

  void confirmar() { enviados_++; }

  // Guarda el avance una sola vez por pasada y borra los archivos si quedó vacío.
  void guardarAvance() {
    if (total_ > 0 && enviados_ >= total_) {
      LittleFS.remove(ARCHIVO);
      LittleFS.remove(ENVIADOS);
      total_ = enviados_ = 0;
      return;
    }
    escribirEnviados(enviados_);
  }

  static uint8_t aMediciones(const Registro &r, Medicion *out) {
    for (uint8_t i = 0; i < r.n; i++) out[i] = {r.variable[i], r.valor100[i] / 100.0f};
    return r.n;
  }

 private:
  Registro lote_[LOTE_RAM];
  uint8_t nLote_ = 0;
  uint32_t total_ = 0;
  uint32_t enviados_ = 0;

  static uint16_t crc16(const uint8_t *d, size_t n) {
    uint16_t c = 0xFFFF;
    while (n--) {
      c ^= (uint16_t)(*d++) << 8;
      for (uint8_t i = 0; i < 8; i++) c = (c & 0x8000) ? (c << 1) ^ 0x1021 : (c << 1);
    }
    return c;
  }

  uint32_t capacidad() const {
#if defined(ESP8266)
    FSInfo info;
    LittleFS.info(info);
    return (uint32_t)((info.totalBytes * USO_MAX) / sizeof(Registro));
#else
    return (uint32_t)((LittleFS.totalBytes() * USO_MAX) / sizeof(Registro));
#endif
  }

  uint32_t leerEnviados() {
    uint32_t n = 0;
    File f = LittleFS.open(ENVIADOS, "r");
    if (f && f.size() == sizeof(n)) f.read((uint8_t *)&n, sizeof(n));
    if (f) f.close();
    return n;
  }

  void escribirEnviados(uint32_t n) {
    File f = LittleFS.open(ENVIADOS, "w");
    if (!f) return;
    f.write((const uint8_t *)&n, sizeof(n));
    f.close();
  }

  // Buffer lleno: descarta el 25 % más antiguo de lo pendiente.
  void compactar() {
    uint32_t pend = total_ - enviados_;
    uint32_t descartar = max<uint32_t>(pend / 4, 1);
    Serial.print("[BUFFER] Lleno: se descartan las ");
    Serial.print(descartar);
    Serial.println(" lecturas mas antiguas");
    File src = LittleFS.open(ARCHIVO, "r");
    File dst = LittleFS.open(TEMP, "w");
    if (!src || !dst) { if (src) src.close(); if (dst) dst.close(); return; }
    src.seek((enviados_ + descartar) * sizeof(Registro));
    uint8_t tmp[sizeof(Registro) * 8];
    uint32_t copiados = 0;
    while (src.available()) {
      size_t n = src.read(tmp, sizeof(tmp));
      if (n == 0) break;
      n -= n % sizeof(Registro);
      dst.write(tmp, n);
      copiados += n / sizeof(Registro);
    }
    src.close();
    dst.close();
    LittleFS.remove(ARCHIVO);
    LittleFS.rename(TEMP, ARCHIVO);
    total_ = copiados;
    enviados_ = 0;
    escribirEnviados(0);
  }
};
