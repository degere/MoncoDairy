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

## Seguridad (Firebase)
- El nodo inicia sesión con su propia cuenta de Firebase Authentication (`NODE_EMAIL` y `NODE_PASSWORD` en `secrets.h`). Ya no usa el modo de prueba.
- Esa cuenta la crea `python manage.py configurar_firebase --node-id WEMOS-D1-01` (en `django/`), que además registra el nodo en `/nodos_autorizados` y despliega `database.rules.json`.
- Las reglas solo dejan escribir en `/telemetria` a nodos autorizados, con el formato nuevo (`mediciones`) y con `dispositivo` igual a su `NODE_ID`. Nadie puede leer Realtime Database desde fuera: solo Django, con su cuenta de servicio.
- Para un nodo nuevo: repetir el comando con otro `--node-id` y poner sus credenciales en el `secrets.h` de ese nodo.
- Si un nodo se pierde o se roba: `python manage.py configurar_firebase --node-id <ID> --rotar-clave` deja inútil la clave anterior.

## Actualización remota (OTA)
Con el nodo encendido y en la misma red Wi-Fi, en Arduino IDE aparece como puerto de red con el nombre `NODE_ID`. Pide `OTA_PASSWORD` (en `secrets.h`). Así se actualiza el firmware sin desconectar el nodo del corral.

## Sensores de cama (HU-002)
`config.h` admite un sensor capacitivo de humedad enterrado en la paja (`VAR_HUMEDAD_CAMA`) con el sensor analógico genérico. Con él, la app activa el índice "Estado de la cama". Ojo: el ESP8266 tiene una sola entrada analógica, y si la usa el LDR se necesita un ADC externo (ADS1115).

## Humedad del suelo / indice de barro
El indice de barro (limites de Atterberg) necesita `humedad_suelo_pct`: la humedad w del suelo en % sobre masa seca.
1. Conectar el sensor de agua a la entrada analogica. El ESP8266 solo tiene A0: si el LDR la usa, poner `USAR_LDR 0` en `config.h` (o usar un ADS1115). Si ambos quedan en el mismo pin, el sketch no compila.
2. Poner `USAR_HUMEDAD_SUELO 1` en `config.h`.
3. Calibrar en 2 puntos (`SUELO_RAW_1/SUELO_PCT_1` y `SUELO_RAW_2/SUELO_PCT_2`): leer el valor crudo del monitor serie con suelo seco y con una muestra de humedad w conocida (medida en laboratorio). Sin calibrar, el valor no es confiable.
4. Django y la app usan la variable apenas llega a Firebase y calculan el indice (limites LL/LP en `django/sensores/indices.py` y `Flutter/lib/core/indices.dart`).
