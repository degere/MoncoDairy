# Nodo MoncoDairy Sense (ESP8266 / WeMos D1)

Sketch final del nodo de monitoreo del corral (sala de partos / ternereros).

- Sensores: DHT11 (temperatura y humedad, pin D2) y LDR (luz, pin A0).
- Lectura cada 30 s. Envío a Firebase Realtime Database en `/telemetria/<ts>_<nodo>`.
- Sin internet: las lecturas se guardan en LittleFS (`/lecturas.bin`) y se reenvían al volver la conexión (envío idempotente, sin duplicados).
- Hora por NTP; si no hay hora, el registro se marca como estimado.

## Cómo usarlo
1. Copiar `secrets.example.h` como `secrets.h` y completar WiFi, `API_KEY` y `DATABASE_URL` del proyecto `moncopulli-bef38`. `secrets.h` está en `.gitignore`: nunca se sube al repositorio.
2. Abrir `CuidadodeTerneros.ino` en Arduino IDE.
3. Placa: WeMos D1 (ESP8266). En *Flash Size* elegir una opción con sistema de archivos, por ejemplo `4MB (FS:2MB)`.
4. Ajustar `NODE_ID`, `CORRAL_ID` y `SECTOR` en `config.h` si el nodo es otro.
5. Compilar y cargar.
