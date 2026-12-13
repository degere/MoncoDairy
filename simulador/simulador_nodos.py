#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Simulador de nodos MoncoDairy (reemplaza al ESP8266 durante la presentación).

Cada nodo simulado inicia sesión en Firebase Auth con su propio usuario autorizado
(igual que el WeMos real) y escribe en /telemetria con el mismo formato que el firmware,
así que las reglas de seguridad, Django y la app lo tratan como un nodo verdadero.

Uso rápido (desde la carpeta simulador/):
    python simulador_nodos.py --en-seco --una-vez          # ver los datos sin enviarlos
    python simulador_nodos.py                              # todos los nodos de nodos_sim.json, escenario normal
    python simulador_nodos.py --escenario demo             # recorre todos los escenarios
    python simulador_nodos.py --solo SIM-TERNERERA-02 --escenario calor
    python simulador_nodos.py --corte-tras 3 --corte-lecturas 5   # simula un corte de internet y el buffer LittleFS

Mientras corre, escribe el nombre de un escenario y Enter para cambiarlo en vivo
(normal, calor, frio, cama_mojada, aire, ruido, noche, demo). "salir" lo detiene.

Solo usa la biblioteca estándar de Python (3.9 o superior).
"""
from __future__ import annotations

import argparse
import json
import math
import random
import re
import sys
import threading
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

AQUI = Path(__file__).resolve().parent
RAIZ = AQUI.parent

# ---------------------------------------------------------------- sensores y perfiles
# Mismas claves que nodo/CuidadodeTerneros/sensores.h y la lista blanca de database.rules.json
VARIABLES = {
    "temperatura_c":      {"min": -10, "max": 45,   "ruido": 0.15, "dec": 1},
    "humedad_pct":        {"min": 5,   "max": 100,  "ruido": 0.6,  "dec": 1},
    "luz_pct":            {"min": 0,   "max": 100,  "ruido": 1.0,  "dec": 0},
    "ruido_db":           {"min": 30,  "max": 110,  "ruido": 1.5,  "dec": 1},
    "nh3_ppm":            {"min": 0,   "max": 100,  "ruido": 0.4,  "dec": 1},
    "co2_ppm":            {"min": 380, "max": 6000, "ruido": 25,   "dec": 0},
    "viento_ms":          {"min": 0,   "max": 15,   "ruido": 0.2,  "dec": 1},
    "humedad_cama_pct":   {"min": 10,  "max": 100,  "ruido": 0.5,  "dec": 1},
    "temperatura_cama_c": {"min": -5,  "max": 40,   "ruido": 0.15, "dec": 1},
}

PERFILES = {
    # El WeMos real: DHT11 (temperatura y humedad) + LDR KY-018 (luz)
    "arduino": ["temperatura_c", "humedad_pct", "luz_pct"],
    "completo": list(VARIABLES),
}

# Escenarios: valores objetivo que reemplazan al clima normal (las demás variables siguen normales)
ESCENARIOS = {
    "normal": {},
    "calor": {"temperatura_c": 31, "humedad_pct": 70, "viento_ms": 0.3, "co2_ppm": 1300},   # ITH ~83: emergencia
    "frio": {"temperatura_c": 4, "humedad_pct": 90, "viento_ms": 4.5, "temperatura_cama_c": 3},  # bajo confort térmico
    "cama_mojada": {"humedad_cama_pct": 82, "humedad_pct": 93, "temperatura_cama_c": 11, "nh3_ppm": 14},
    "aire": {"nh3_ppm": 30, "co2_ppm": 3600, "viento_ms": 0.1},                              # amoníaco y CO2 en riesgo
    "ruido": {"ruido_db": 89},
    "noche": {"luz_pct": 0},
}
SECUENCIA_DEMO = ["normal", "calor", "normal", "frio", "cama_mojada", "aire", "ruido", "normal"]

NOMBRES_CORRAL = {1: "Ternerera", 2: "Ternerera colectiva", 3: "Maternidad"}


def clima_normal(var: str, ahora: datetime) -> float:
    """Valores típicos de un galpón en Los Lagos con ciclo diario (verano austral)."""
    h = ahora.hour + ahora.minute / 60
    dia = math.sin((h - 9) / 24 * 2 * math.pi)          # máximo ~15 h, mínimo ~3 h
    luz_dia = max(0.0, math.sin((h - 6) / 15 * math.pi)) if 6 <= h <= 21 else 0.0
    return {
        "temperatura_c": 15 + 6 * dia,
        "humedad_pct": 72 - 14 * dia,
        "luz_pct": 85 * luz_dia,
        "ruido_db": 52 + 6 * luz_dia,
        "nh3_ppm": 4.0,
        "co2_ppm": 850 + 150 * (1 - luz_dia),
        "viento_ms": 1.2 + 0.8 * luz_dia,
        "humedad_cama_pct": 45,
        "temperatura_cama_c": 14 + 4 * dia,
    }[var]


# ---------------------------------------------------------------- nodo simulado
class NodoSimulado:
    def __init__(self, cfg: dict, api_key: str, db_url: str, en_seco: bool):
        self.node_id = cfg["node_id"]
        self.corral_id = int(cfg["corral_id"])
        self.variables = PERFILES.get(cfg.get("perfil", "completo"), PERFILES["completo"])
        self.email = cfg.get("email")
        self.password = cfg.get("password")
        self.api_key = api_key
        self.db_url = db_url.rstrip("/")
        self.en_seco = en_seco
        self.token = None
        self.token_vence = 0.0
        self.valores = {v: clima_normal(v, datetime.now()) for v in self.variables}
        self.buffer: list[dict] = []     # lecturas guardadas durante un corte (como LittleFS)
        self.enviadas = 0
        self.mac = f"02:4D:44:53:49:{self.corral_id:02d}"  # MAC local administrada, no choca con equipos reales

    # ---- autenticación (Firebase Auth REST, igual que Firebase_ESP_Client)
    def _iniciar_sesion(self):
        url = f"https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key={self.api_key}"
        cuerpo = json.dumps({"email": self.email, "password": self.password, "returnSecureToken": True}).encode()
        req = urllib.request.Request(url, data=cuerpo, headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=15) as r:
                datos = json.loads(r.read())
        except urllib.error.HTTPError as e:
            raise RuntimeError(f"login rechazado ({e.code}): {e.read().decode(errors='replace')[:160]}") from e
        self.token = datos["idToken"]
        self.token_vence = time.time() + int(datos.get("expiresIn", 3600)) - 300

    def _token_vigente(self) -> str:
        if not self.token or time.time() >= self.token_vence:
            self._iniciar_sesion()
        return self.token

    # ---- generación de lecturas
    def medir(self, escenario: str, ahora: datetime) -> dict:
        objetivos = ESCENARIOS.get(escenario, {})
        mediciones = {}
        for var in self.variables:
            spec = VARIABLES[var]
            objetivo = objetivos.get(var, clima_normal(var, ahora))
            # se acerca al objetivo de a poco (como un galpón real) y suma el ruido propio del sensor
            actual = self.valores[var] + (objetivo - self.valores[var]) * 0.35 + random.gauss(0, spec["ruido"])
            actual = min(spec["max"], max(spec["min"], actual))
            self.valores[var] = actual
            mediciones[var] = round(actual, spec["dec"]) if spec["dec"] else int(round(actual))
        return mediciones

    def armar_registro(self, mediciones: dict, ts: datetime, retrasado: bool) -> dict:
        registro = {
            "dispositivo": self.node_id,
            "corral_id": self.corral_id,
            "timestamp": ts.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "timestamp_s": int(ts.timestamp()),
            "recibido_ms": {".sv": "timestamp"},
            "mediciones": mediciones,
            "meta": {
                "estado": "VALIDO" if mediciones else "ERROR_SENSOR",
                "sector": f"Corral {self.corral_id} - {NOMBRES_CORRAL.get(self.corral_id, 'Galpon')} (simulado)"[:64],
                "mac": self.mac,
                "rssi": random.randint(-68, -52),
            },
        }
        if retrasado:
            registro["meta"]["retrasado"] = True
        return registro

    # ---- envío
    def enviar(self, registro: dict) -> str:
        if self.en_seco:
            return "en seco"
        for intento in (1, 2):
            url = f"{self.db_url}/telemetria.json?auth={self._token_vigente()}"
            req = urllib.request.Request(url, data=json.dumps(registro).encode(), method="POST",
                                         headers={"Content-Type": "application/json"})
            try:
                with urllib.request.urlopen(req, timeout=15) as r:
                    return json.loads(r.read()).get("name", "ok")
            except urllib.error.HTTPError as e:
                if e.code == 401 and intento == 1:
                    self.token = None   # token vencido o revocado: inicia sesión de nuevo
                    continue
                raise RuntimeError(f"HTTP {e.code}: {e.read().decode(errors='replace')[:200]}") from e
        raise RuntimeError("sin respuesta")


# ---------------------------------------------------------------- utilidades
def leer_api_key(config: dict) -> str:
    if config.get("api_key"):
        return config["api_key"]
    gs = RAIZ / "Flutter" / "android" / "app" / "google-services.json"
    if gs.exists():
        datos = json.loads(gs.read_text(encoding="utf-8"))
        for cliente in datos.get("client", []):
            for k in cliente.get("api_key", []):
                if k.get("current_key"):
                    return k["current_key"]
    secrets_h = RAIZ / "nodo" / "CuidadodeTerneros" / "secrets.h"
    if secrets_h.exists():
        m = re.search(r'#define\s+API_KEY\s+"([^"]+)"', secrets_h.read_text(encoding="utf-8", errors="ignore"))
        if m:
            return m.group(1)
    raise SystemExit("No encontré la API key de Firebase (google-services.json o secrets.h).")


def describir(m: dict) -> str:
    cortos = {"temperatura_c": "T", "humedad_pct": "HR", "luz_pct": "Luz", "ruido_db": "dB", "nh3_ppm": "NH3",
              "co2_ppm": "CO2", "viento_ms": "Viento", "humedad_cama_pct": "Cama%", "temperatura_cama_c": "CamaT"}
    texto = " ".join(f"{cortos[k]}={v}" for k, v in m.items())
    if "temperatura_c" in m and "humedad_pct" in m:
        t, hr = m["temperatura_c"], m["humedad_pct"]
        ith = (1.8 * t + 32) - (0.55 - 0.0055 * hr) * (1.8 * t - 26)   # NRC 1971, igual que Django
        texto += f" | ITH={ith:.1f}"
    return texto


class EstadoEscenario:
    def __init__(self, inicial: str, minutos_demo: float):
        self.base = inicial
        self.minutos_demo = minutos_demo
        self.inicio = time.time()
        self.activo = True

    def cambiar(self, nombre: str):
        self.base = nombre
        self.inicio = time.time()

    def actual(self) -> str:
        if self.base != "demo":
            return self.base
        paso = int((time.time() - self.inicio) / (self.minutos_demo * 60))
        return SECUENCIA_DEMO[paso % len(SECUENCIA_DEMO)]


def escuchar_teclado(estado: EstadoEscenario):
    validos = set(ESCENARIOS) | {"demo"}
    while estado.activo:
        try:
            linea = input().strip().lower()
        except (EOFError, KeyboardInterrupt):
            return
        if linea in ("salir", "q", "exit"):
            estado.activo = False
            return
        if linea in validos:
            estado.cambiar(linea)
            print(f">> Escenario cambiado a: {linea}", flush=True)
        elif linea:
            print(f">> Escenarios válidos: {', '.join(sorted(validos))} (o 'salir')", flush=True)


# ---------------------------------------------------------------- programa principal
def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace", line_buffering=True)
    except Exception:
        pass

    p = argparse.ArgumentParser(description="Simulador de nodos MoncoDairy para Firebase")
    p.add_argument("--config", default=str(AQUI / "nodos_sim.json"))
    p.add_argument("--escenario", default="normal", choices=sorted(set(ESCENARIOS) | {"demo"}))
    p.add_argument("--minutos-escenario", type=float, default=3, help="duración de cada escenario en modo demo")
    p.add_argument("--intervalo", type=float, default=30, help="segundos entre lecturas (el nodo real usa 30)")
    p.add_argument("--solo", nargs="*", help="node_id de los nodos a simular (por defecto todos)")
    p.add_argument("--una-vez", action="store_true", help="envía una lectura por nodo y termina")
    p.add_argument("--en-seco", action="store_true", help="no envía nada, solo muestra las lecturas")
    p.add_argument("--corte-tras", type=int, default=0, help="lectura en que empieza un corte de internet simulado")
    p.add_argument("--corte-lecturas", type=int, default=0, help="cuántas lecturas dura el corte (van al buffer)")
    args = p.parse_args()

    ruta = Path(args.config)
    if ruta.exists():
        config = json.loads(ruta.read_text(encoding="utf-8"))
    elif args.en_seco:
        config = {"database_url": "", "nodos": [
            {"node_id": "SIM-WEMOS-01", "corral_id": 1, "perfil": "arduino"},
            {"node_id": "SIM-TERNERERA-02", "corral_id": 2, "perfil": "completo"},
            {"node_id": "SIM-MATERNIDAD-03", "corral_id": 3, "perfil": "completo"}]}
    else:
        raise SystemExit(f"No existe {ruta}. Créalo con (desde django/): python manage.py configurar_firebase "
                         f"--node-id SIM-TERNERERA-02 --corral 2 --guardar-en ..\\simulador\\nodos_sim.json")

    api_key = "" if args.en_seco else leer_api_key(config)
    nodos = [NodoSimulado(n, api_key, config.get("database_url", ""), args.en_seco)
             for n in config["nodos"] if not args.solo or n["node_id"] in args.solo]
    if not nodos:
        raise SystemExit("Ningún nodo coincide con --solo.")

    estado = EstadoEscenario(args.escenario, args.minutos_escenario)
    print(f"Simulando {len(nodos)} nodo(s): " + ", ".join(f"{n.node_id} (corral {n.corral_id})" for n in nodos))
    print("Destino: " + ("ninguno (en seco)" if args.en_seco else f"{config['database_url']}/telemetria"))
    if not args.una_vez:
        print("Escribe un escenario + Enter para cambiarlo, o 'salir'. Ctrl+C también detiene.\n")
        threading.Thread(target=escuchar_teclado, args=(estado,), daemon=True).start()

    lectura = 0
    try:
        while estado.activo:
            lectura += 1
            ahora = datetime.now(timezone.utc)
            escenario = estado.actual()
            en_corte = args.corte_lecturas > 0 and args.corte_tras < lectura <= args.corte_tras + args.corte_lecturas
            for nodo in nodos:
                mediciones = nodo.medir(escenario, datetime.now())
                hora = datetime.now().strftime("%H:%M:%S")
                if en_corte:
                    nodo.buffer.append(nodo.armar_registro(mediciones, ahora, retrasado=True))
                    print(f"[{hora}] {nodo.node_id} SIN INTERNET -> buffer ({len(nodo.buffer)}) {describir(mediciones)}")
                    continue
                try:
                    # al volver la conexión primero vacía el buffer (lo más antiguo primero), como el firmware
                    while nodo.buffer:
                        nodo.enviar(nodo.buffer[0])
                        nodo.buffer.pop(0)
                        nodo.enviadas += 1
                        print(f"[{hora}] {nodo.node_id} reenvió lectura atrasada ({len(nodo.buffer)} pendientes)")
                    clave = nodo.enviar(nodo.armar_registro(mediciones, ahora, retrasado=False))
                    nodo.enviadas += 1
                    print(f"[{hora}] {nodo.node_id} [{escenario}] {describir(mediciones)} -> {clave}")
                except Exception as e:  # sin red: guarda en buffer y sigue
                    nodo.buffer.append(nodo.armar_registro(mediciones, ahora, retrasado=True))
                    print(f"[{hora}] {nodo.node_id} ERROR ({e}); guardada en buffer ({len(nodo.buffer)})")
            if args.una_vez:
                break
            fin = time.time() + args.intervalo
            while estado.activo and time.time() < fin:
                time.sleep(0.5)
    except KeyboardInterrupt:
        pass
    pendientes = sum(len(n.buffer) for n in nodos)
    print(f"\nDetenido. Lecturas enviadas: {sum(n.enviadas for n in nodos)}"
          + (f" | {pendientes} quedaron en buffer sin enviar" if pendientes else ""))


if __name__ == "__main__":
    main()
