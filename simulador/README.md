# Simulador de nodos MoncoDairy

Reemplaza al WeMos D1 (ESP8266) durante la presentación. Cada nodo simulado entra a Firebase con su
propio usuario autorizado y escribe en `/telemetria` con el mismo formato que el firmware, así que pasa
por las reglas de seguridad, Django calcula los índices y la app muestra corrales y alertas igual que
con el hardware real.

| Nodo simulado      | Corral | Perfil    | Sensores                                                        |
|--------------------|--------|-----------|-----------------------------------------------------------------|
| SIM-WEMOS-01       | 1      | arduino   | DHT11 (temperatura, humedad) + LDR (luz): igual que el nodo real |
| SIM-TERNERERA-02   | 2      | completo  | los 9 sensores del proyecto                                     |
| SIM-MATERNIDAD-03  | 3      | completo  | los 9 sensores (corral de maternidad: solo lo ven los roles con `ver_maternidad`) |

Si el WeMos real está encendido en el corral 1, simula solo los otros dos:
`python simulador_nodos.py --solo SIM-TERNERERA-02 SIM-MATERNIDAD-03`.

## Preparación (una vez)

Las credenciales quedan en `nodos_sim.json`, que **no se versiona**. Desde `django\`:

```powershell
.\venv\Scripts\python.exe manage.py configurar_firebase --node-id SIM-WEMOS-01 --corral 1 --perfil arduino --guardar-en ..\simulador\nodos_sim.json
.\venv\Scripts\python.exe manage.py configurar_firebase --node-id SIM-TERNERERA-02 --corral 2 --guardar-en ..\simulador\nodos_sim.json
.\venv\Scripts\python.exe manage.py configurar_firebase --node-id SIM-MATERNIDAD-03 --corral 3 --guardar-en ..\simulador\nodos_sim.json
```

Repetir un comando genera una contraseña nueva para ese nodo y actualiza el archivo.

## Uso

```powershell
cd simulador
python simulador_nodos.py --en-seco --una-vez        # muestra lecturas sin enviarlas
python simulador_nodos.py                            # todos los nodos, escenario normal, cada 30 s
python simulador_nodos.py --escenario demo --intervalo 10 --minutos-escenario 2
python simulador_nodos.py --corte-tras 3 --corte-lecturas 5   # corte de internet + reenvío del buffer
```

O doble clic en `iniciar_simulador.bat` (modo demo).

Mientras corre, escribe un escenario y Enter para cambiarlo en vivo:

| Escenario     | Qué provoca en la app                                         |
|---------------|---------------------------------------------------------------|
| `normal`      | ciclo diario típico de un galpón en Los Lagos                 |
| `calor`       | ITH ≈ 83 → estrés por calor (emergencia)                      |
| `frio`        | 4 °C con viento → bajo la zona de confort del ternero         |
| `cama_mojada` | humedad de cama ≥ 75 % → riesgo de cama y de patógenos        |
| `aire`        | NH3 ≈ 30 ppm y CO2 ≈ 3600 ppm → calidad de aire en riesgo     |
| `ruido`       | ≈ 89 dB → confort acústico en riesgo                          |
| `noche`       | luz 0 %                                                       |
| `demo`        | recorre normal → calor → normal → frío → cama → aire → ruido   |

Los valores cambian de a poco (35 % por lectura hacia el objetivo), así que un escenario tarda unas
3 o 4 lecturas en notarse por completo, como pasaría en un galpón real.

## Sobre C:\Sensores

La aplicación de `C:\Sensores` (simulador Tkinter por regiones de Chile) no sirve tal cual: escribe en el
proyecto Firebase antiguo (`cuidado-de-vacas`), en la ruta `/buffer_sensores_terreno`, con sesión anónima
y con otro formato y otros sensores (pH, FC-28). Las reglas actuales de `moncopulli-bef38` rechazan todo eso.
Este simulador toma su idea de escenarios y clima, pero habla el mismo idioma que el nodo real.
