#pragma once
// =========================================================================
// SENSORES MODULARES
// Cada sensor implementa la interfaz SensorNodo y entrega una o más Medicion
// (variable + valor). El resto del programa no sabe qué sensor es.
//
// Para agregar un sensor nuevo:
//   1. Si mide algo nuevo, agrega la variable al enum Variable y a claveVariable()
//      (y la misma clave en django/sensores/indices.py y Flutter lib/core/indices.dart).
//   2. Escribe una clase que herede de SensorNodo (o usa SensorAnalogico).
//   3. Regístrala en crearSensores() del .ino.
// =========================================================================
#include <Arduino.h>
#include "config.h"

// Claves iguales a las de Django y Flutter.
enum Variable : uint8_t {
  VAR_TEMPERATURA = 1,  // temperatura_c
  VAR_HUMEDAD     = 2,  // humedad_pct
  VAR_LUZ         = 3,  // luz_pct
  VAR_RUIDO       = 4,  // ruido_db
  VAR_NH3         = 5,  // nh3_ppm
  VAR_CO2         = 6,  // co2_ppm
  VAR_VIENTO      = 7,  // viento_ms
  VAR_HUMEDAD_CAMA = 8, // humedad_cama_pct (sensor capacitivo enterrado en la paja)
  VAR_TEMP_CAMA    = 9, // temperatura_cama_c
  VAR_HUMEDAD_SUELO = 10, // humedad_suelo_pct (sensor de agua en el suelo; indice de barro)
};

inline const char *claveVariable(uint8_t v) {
  switch (v) {
    case VAR_TEMPERATURA: return "temperatura_c";
    case VAR_HUMEDAD:     return "humedad_pct";
    case VAR_LUZ:         return "luz_pct";
    case VAR_RUIDO:       return "ruido_db";
    case VAR_NH3:         return "nh3_ppm";
    case VAR_CO2:         return "co2_ppm";
    case VAR_VIENTO:      return "viento_ms";
    case VAR_HUMEDAD_CAMA: return "humedad_cama_pct";
    case VAR_TEMP_CAMA:    return "temperatura_cama_c";
    case VAR_HUMEDAD_SUELO: return "humedad_suelo_pct";
    default:              return nullptr;
  }
}

struct Medicion {
  uint8_t variable;
  float valor;
};

class SensorNodo {
 public:
  virtual ~SensorNodo() {}
  virtual const char *nombre() const = 0;
  virtual void iniciar() {}
  // Escribe hasta `max` mediciones válidas en `out` y devuelve cuántas escribió (0 = falla).
  virtual uint8_t leer(Medicion *out, uint8_t max) = 0;
};

// ---------------------------------------------------------------- DHT11/22
#if USAR_DHT
#include "DHT.h"
class SensorDHT : public SensorNodo {
 public:
  SensorDHT(uint8_t pin, uint8_t tipo) : dht_(pin, tipo) {}
  const char *nombre() const override { return "DHT"; }
  void iniciar() override { dht_.begin(); }
  uint8_t leer(Medicion *out, uint8_t max) override {
    uint8_t n = 0;
    float t = dht_.readTemperature();
    float h = dht_.readHumidity();
    if (isnan(t)) Serial.println("[ERROR SENSOR] DHT: no se pudo leer la temperatura (revisa cableado, pin y DHT_TIPO)");
    if (isnan(h)) Serial.println("[ERROR SENSOR] DHT: no se pudo leer la humedad (revisa cableado, pin y DHT_TIPO)");
    if (!isnan(t) && n < max) out[n++] = {VAR_TEMPERATURA, t};
    if (!isnan(h) && n < max) out[n++] = {VAR_HUMEDAD, h};
    return n;
  }

 private:
  DHT dht_;
};
#endif

// ---------------------------------------------------------------- LDR (luz relativa)
class SensorLDR : public SensorNodo {
 public:
  SensorLDR(uint8_t pin, bool invertido) : pin_(pin), invertido_(invertido) {}
  const char *nombre() const override { return "LDR"; }
  uint8_t leer(Medicion *out, uint8_t max) override {
    if (max == 0) return 0;
    const float tope = 1023.0f;
    float pct = analogRead(pin_) * 100.0f / tope;
    if (invertido_) pct = 100.0f - pct;
    out[0] = {VAR_LUZ, constrain(pct, 0.0f, 100.0f)};
    return 1;
  }

 private:
  uint8_t pin_;
  bool invertido_;
};

// ---------------------------------------------------------------- Analógico genérico
// Sirve para cualquier sensor de salida analógica con calibración lineal.
class SensorAnalogico : public SensorNodo {
 public:
  SensorAnalogico(const char *nombre, uint8_t pin, uint8_t variable, float escala, float desplazamiento)
      : nombre_(nombre), pin_(pin), variable_(variable), escala_(escala), desplazamiento_(desplazamiento) {}
  const char *nombre() const override { return nombre_; }
  uint8_t leer(Medicion *out, uint8_t max) override {
    if (max == 0) return 0;
    out[0] = {variable_, escala_ * analogRead(pin_) + desplazamiento_};
    return 1;
  }

 private:
  const char *nombre_;
  uint8_t pin_, variable_;
  float escala_, desplazamiento_;
};

// ---------------------------------------------------------------- Humedad del suelo (sensor de agua)
// Alimenta el indice de barro (limites de Atterberg): el valor debe ser la humedad w del suelo en %
// sobre masa seca. Se calibra con 2 puntos (ver SUELO_* en config.h): lectura cruda -> % de humedad.
#if USAR_HUMEDAD_SUELO
class SensorHumedadSuelo : public SensorNodo {
 public:
  explicit SensorHumedadSuelo(uint8_t pin) : pin_(pin) {}
  const char *nombre() const override { return "HumedadSuelo"; }
  uint8_t leer(Medicion *out, uint8_t max) override {
    if (max == 0) return 0;
    uint32_t suma = 0;
    for (uint8_t i = 0; i < 8; i++) {  // promedio de 8 lecturas: el ADC del ESP8266 es ruidoso
      suma += analogRead(pin_);
      delay(5);
    }
    float cruda = suma / 8.0f;
    float pct = SUELO_PCT_1 + (cruda - SUELO_RAW_1) * (SUELO_PCT_2 - SUELO_PCT_1) / (SUELO_RAW_2 - SUELO_RAW_1);
    out[0] = {VAR_HUMEDAD_SUELO, constrain(pct, 0.0f, 100.0f)};
    return 1;
  }

 private:
  uint8_t pin_;
};
#endif
