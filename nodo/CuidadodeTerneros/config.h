#pragma once
// =========================================================================
// CONFIGURACIÓN DEL NODO  (lo único que normalmente hay que editar)
// Las credenciales (Wi-Fi y Firebase) están en secrets.h, que no se sube al repositorio.
// En Arduino IDE elige una Flash Size con sistema de archivos, ej. "4MB (FS:2MB OTA:~1019KB)".
// =========================================================================
#include "secrets.h"

// ---- Identidad del nodo ----
#define NODE_ID   "WEMOS-D1-01"
#define CORRAL_ID 1                              // Corral 1 = datos reales
#define SECTOR    "Sala_de_Partos_Maternidad"

// ---- Tiempos ----
#define INTERVALO_LECTURA_MS 30000UL             // una lectura y envío cada 30 s (flujo acordado el 16/11)
#define INTERVALO_REENVIO_MS 2000UL              // cada cuánto vacía el buffer offline
#define INTERVALO_RELOJ_MS   600000UL            // guarda la hora cada 10 min

// =========================================================================
// SENSORES CONECTADOS: 1 = conectado, 0 = no conectado.
// Cada sensor activo agrega sus variables a la lectura, y Django y la app
// activan solos los índices que esas variables permiten (ITH, confort, etc.).
// =========================================================================

// DHT: temperatura + humedad relativa
#define USAR_DHT 1
#if defined(ESP8266)
  #define DHT_PIN D2
#else
  #define DHT_PIN 4
#endif
#define DHT_TIPO DHT11        // DHT11 (azul) o DHT22 (blanco, AM2302). Debe coincidir con el sensor.

// LDR KY-018: luz relativa 0–100 % en la entrada analógica
#define USAR_LDR 1
#define LDR_PIN A0
#define LDR_INVERTIDO 1       // 1 si la lectura SUBE cuando está oscuro (cableado habitual del KY-018)

// Sensor analógico genérico (micrófono, MQ-135, anemómetro...): valor = ESCALA * lectura + DESPLAZAMIENTO
// OJO: el ESP8266 tiene una sola entrada analógica (A0). Si ya la usa el LDR, este sensor
// necesita un multiplexor o un ADC externo (ej. ADS1115).
#define USAR_ANALOGICO_EXTRA 0
#define ANALOGICO_PIN            A0
#define ANALOGICO_VARIABLE       VAR_RUIDO   // VAR_RUIDO, VAR_NH3, VAR_CO2, VAR_VIENTO, VAR_HUMEDAD_CAMA o VAR_TEMP_CAMA
#define ANALOGICO_ESCALA         0.1f        // calibrar con un instrumento de referencia
#define ANALOGICO_DESPLAZAMIENTO 30.0f

// Humedad del suelo (sensor de agua, p. ej. capacitivo): entrega humedad_suelo_pct para el indice de barro.
// OJO: usa la entrada analogica. Si el LDR ya usa A0, desactiva el LDR (USAR_LDR 0) o usa un ADC externo.
#define USAR_HUMEDAD_SUELO 0
#define SUELO_PIN A0
// Calibracion en 2 puntos (OBLIGATORIA antes de usar los datos): lectura cruda del ADC (0-1023) y la
// humedad real w (% sobre masa seca, medida en laboratorio con muestras del corral).
#define SUELO_RAW_1 1023      // lectura con suelo seco
#define SUELO_PCT_1 0.0f      // w del suelo seco
#define SUELO_RAW_2 450       // lectura con una muestra de humedad conocida
#define SUELO_PCT_2 40.0f     // w de esa muestra
