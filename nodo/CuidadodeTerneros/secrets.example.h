#pragma once
// =========================================================================
// PLANTILLA DE CREDENCIALES
// Copia este archivo como secrets.h (que está en .gitignore) y completa los valores.
// =========================================================================

// ---- Red Wi-Fi ----
#define WIFI_SSID     "NOMBRE_DE_TU_WIFI"
#define WIFI_PASSWORD "CLAVE_DE_TU_WIFI"

// ---- Firebase (google-services.json) ----
#define API_KEY      "TU_API_KEY_DE_FIREBASE"
#define DATABASE_URL "https://TU-PROYECTO-default-rtdb.firebaseio.com"

// ---- Cuenta del nodo en Firebase Authentication ----
// La genera: python manage.py configurar_firebase --node-id WEMOS-D1-01
#define NODE_EMAIL    "wemos-d1-01@nodos.moncodairy.cl"
#define NODE_PASSWORD "CLAVE_GENERADA_POR_EL_COMANDO"

// ---- Actualizacion remota (OTA) por Wi-Fi local ----
#define OTA_PASSWORD  "CLAVE_PARA_ACTUALIZAR_POR_RED"
