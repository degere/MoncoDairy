"""
Catálogo de variables de sensores e índices de salud y bienestar para terneros.

Diseño modular:
  * Cada variable que puede medir un nodo tiene una clave fija (``temperatura_c``, ``nh3_ppm``...).
  * Cada índice declara qué variables necesita (``requiere``). Solo se calcula cuando la
    lectura trae TODAS esas variables, es decir, cuando el sensor correspondiente está activo.
  * Agregar un sensor nuevo = agregar su clave a VARIABLES. Agregar un índice nuevo =
    escribir una función y registrarla en INDICES. No hay que tocar las vistas.

Este archivo tiene su espejo en la app Flutter (lib/core/indices.dart), para que los
índices también se calculen sin conexión. Si cambias un umbral aquí, cámbialo allá.

Fuentes de los umbrales (terneros):
  * ITH (THI), ecuación NRC (1971):
      ITH = (1,8·T + 32) − (0,55 − 0,0055·HR)·(1,8·T − 26)
    - 69: la frecuencia respiratoria y la temperatura rectal empiezan a subir
      (Dado-Senn et al., 2023, J. Dairy Sci. 106:1039).
    - 72: los terneros muestran estrés por calor (AHDB, Youngstock housing).
    - 78: estrés por calor en terneros (Kovács et al., citado por Texas A&M, 2025).
  * Zona termoneutral / temperatura crítica inferior (TCI):
    - NRC: TCI 15 °C (< 3 semanas) y 10 °C (> 3 semanas) (Penn State Extension).
    - Con velocidad del aire: AHDB, TCI recién nacido 9 °C a 0,2 m/s y 17 °C a 2 m/s;
      1 mes 0 °C y 9 °C.
    - +50 g/día de sustituto lácteo por cada 5 °C bajo 15 °C en < 3 semanas (AHDB).
    - Temperatura crítica superior ~26 °C (Neves et al., 2025, Animals).
  * Humedad y patógenos: mantener HR bajo 80 % reduce la supervivencia de aerosoles con
    microorganismos (DAERA). La evidencia directa HR→neumonía es débil (Teagasc, 2025),
    por eso el "riesgo de patógenos" es un indicador ambiental, no un diagnóstico.
  * Amoníaco: bajo 10 ppm y, si es posible, bajo 5 ppm (UW–Madison Extension, 2025).
    25 ppm es el límite de exposición para personas (NIOSH, 8 h).
  * CO2: 1540 ppm límite recomendado por la industria; 3000 ppm máximo legal en
    alojamientos animales en Finlandia.
  * Ruido: no superar 85 dB (revisión en Animals, 2023); granjas "buenas" hasta 70 dB
    (Dimov et al., 2023, Acoustics).
  * Luz: Directiva 2008/119/CE, iluminación al menos equivalente a la luz natural
    entre las 9 y las 17 h.

La graduación en 4 niveles (OPTIMO, ATENCION, RIESGO, PELIGRO) entre esos umbrales es una
decisión del proyecto, no de las fuentes.
"""

from __future__ import annotations

import math
from typing import Any, Callable, Optional

# ----------------------------------------------------------------------------
# Catálogo de variables (clave -> metadatos). min/max = rango físico válido;
# una lectura fuera de rango se considera falla del sensor.
# ----------------------------------------------------------------------------
VARIABLES: dict[str, dict[str, Any]] = {
    "temperatura_c": {"nombre": "Temperatura del aire", "unidad": "°C", "min": -20.0, "max": 70.0},
    "humedad_pct": {"nombre": "Humedad relativa", "unidad": "%", "min": 0.0, "max": 100.0},
    "luz_pct": {"nombre": "Luz (relativa)", "unidad": "%", "min": 0.0, "max": 100.0},
    "ruido_db": {"nombre": "Ruido", "unidad": "dB", "min": 0.0, "max": 140.0},
    "nh3_ppm": {"nombre": "Amoníaco (NH3)", "unidad": "ppm", "min": 0.0, "max": 500.0},
    "co2_ppm": {"nombre": "Dióxido de carbono (CO2)", "unidad": "ppm", "min": 0.0, "max": 20000.0},
    "viento_ms": {"nombre": "Velocidad del aire", "unidad": "m/s", "min": 0.0, "max": 40.0},
    "humedad_cama_pct": {"nombre": "Humedad de la cama (paja)", "unidad": "%", "min": 0.0, "max": 100.0},
    "temperatura_cama_c": {"nombre": "Temperatura de la cama", "unidad": "°C", "min": -20.0, "max": 80.0},
    "humedad_suelo_pct": {"nombre": "Humedad del suelo del corral (sensor de agua)", "unidad": "%", "min": 0.0, "max": 100.0},
}

# Claves antiguas que todavía envían algunos nodos o el endpoint de ingesta.
ALIAS_VARIABLES = {
    "temperatura_celsius": "temperatura_c",
    "humedad_ambiente_pct": "humedad_pct",
}

OPTIMO, ATENCION, RIESGO, PELIGRO = "OPTIMO", "ATENCION", "RIESGO", "PELIGRO"
ORDEN_NIVEL = {OPTIMO: 0, ATENCION: 1, RIESGO: 2, PELIGRO: 3}

EDAD_DIAS_POR_DEFECTO = 14  # ternerera de neonatos (< 3 semanas): umbrales más exigentes
TEMP_CRITICA_SUPERIOR_C = 26.0

# Límites de Atterberg del suelo del corral, en % de agua sobre masa seca (ASTM D4318).
# VALORES PROVISORIOS (arcilla de baja plasticidad típica): reemplazar por el ensayo de
# laboratorio del suelo real. Espejo de limiteLiquidoPct / limitePlasticoPct en Flutter.
LIMITE_LIQUIDO_PCT = 40.0
LIMITE_PLASTICO_PCT = 20.0

def normalizar_mediciones(crudas: Any) -> Optional[dict[str, float]]:
    """
    Convierte un dict de mediciones a {clave_catalogo: float}.
    Devuelve None si algún valor no es numérico o está fuera del rango físico
    (lectura corrupta). Las claves desconocidas se ignoran.
    """
    if not isinstance(crudas, dict):
        return None
    resultado: dict[str, float] = {}
    for clave_raw, valor in crudas.items():
        clave = ALIAS_VARIABLES.get(str(clave_raw), str(clave_raw))
        meta = VARIABLES.get(clave)
        if meta is None or valor is None:
            continue
        if isinstance(valor, bool) or not isinstance(valor, (int, float)) or not math.isfinite(valor):
            return None
        valor = float(valor)
        if not (meta["min"] <= valor <= meta["max"]):
            return None
        resultado[clave] = round(valor, 2)
    return resultado


# ----------------------------------------------------------------------------
# Utilidades
# ----------------------------------------------------------------------------
def _resultado(id_, nombre, valor, unidad, nivel, mensaje, recomendacion, requiere, fuente, **extra):
    data = {
        "id": id_,
        "nombre": nombre,
        "valor": None if valor is None else round(float(valor), 1),
        "unidad": unidad,
        "nivel": nivel,
        "mensaje": mensaje,
        "recomendacion": recomendacion,
        "requiere": list(requiere),
        "fuente": fuente,
    }
    data.update(extra)
    return data


def calcular_ith(temperatura_c: float, humedad_pct: float) -> float:
    """Índice de temperatura y humedad (ecuación NRC 1971)."""
    t, hr = temperatura_c, humedad_pct
    return (1.8 * t + 32) - (0.55 - 0.0055 * hr) * (1.8 * t - 26)


def punto_de_rocio(temperatura_c: float, humedad_pct: float) -> float:
    """Punto de rocío (fórmula de Magnus, a=17,62, b=243,12 °C)."""
    a, b = 17.62, 243.12
    hr = max(humedad_pct, 1.0)
    gamma = math.log(hr / 100.0) + a * temperatura_c / (b + temperatura_c)
    return b * gamma / (a - gamma)


def temperatura_critica_inferior(edad_dias: int, viento_ms: Optional[float] = None) -> float:
    """
    TCI del ternero. Sin medición de aire usa los valores conservadores NRC;
    con velocidad del aire interpola la tabla AHDB por edad (0–30 días) y aire (0,2–2 m/s).
    """
    if viento_ms is None:
        return 15.0 if edad_dias < 21 else 10.0
    f_edad = min(max(edad_dias / 30.0, 0.0), 1.0)
    f_aire = min(max((viento_ms - 0.2) / 1.8, 0.0), 1.0)
    tci_quieto = 9.0 + (0.0 - 9.0) * f_edad      # 9 °C recién nacido -> 0 °C al mes
    tci_corriente = 17.0 + (9.0 - 17.0) * f_edad  # 17 °C recién nacido -> 9 °C al mes
    return tci_quieto + (tci_corriente - tci_quieto) * f_aire


# ----------------------------------------------------------------------------
# Índices
# ----------------------------------------------------------------------------
def indice_ith(m: dict[str, float], **_ctx) -> dict[str, Any]:
    ith = calcular_ith(m["temperatura_c"], m["humedad_pct"])
    if ith >= 78:
        nivel, msg = PELIGRO, "Estrés por calor en terneros (ITH ≥ 78)."
        rec = "Sombra, ventilación forzada y agua fresca a libre disposición. Revisar respiración."
    elif ith >= 72:
        nivel, msg = RIESGO, "Los terneros muestran estrés por calor (ITH ≥ 72)."
        rec = "Aumentar ventilación, asegurar agua y evitar manejo en horas de calor."
    elif ith >= 69:
        nivel, msg = ATENCION, "Empiezan a subir la respiración y la temperatura rectal (ITH ≥ 69)."
        rec = "Vigilar frecuencia respiratoria y consumo de leche."
    else:
        nivel, msg, rec = OPTIMO, "Sin estrés por calor.", ""
    return _resultado(
        "ith", "Índice de temperatura y humedad (ITH/THI)", ith, "", nivel, msg, rec,
        ["temperatura_c", "humedad_pct"],
        "NRC 1971; Dado-Senn et al. 2023; AHDB; Kovács et al.",
    )


def indice_confort_termico(m: dict[str, float], edad_dias: int = EDAD_DIAS_POR_DEFECTO, **_ctx) -> dict[str, Any]:
    t = m["temperatura_c"]
    viento = m.get("viento_ms")
    tci = temperatura_critica_inferior(edad_dias, viento)
    rec = ""
    if t < tci:
        deficit = tci - t
        nivel = ATENCION if deficit <= 5 else (RIESGO if deficit <= 15 else PELIGRO)
        msg = f"Estrés por frío: {deficit:.1f} °C bajo la temperatura crítica inferior ({tci:.1f} °C)."
        rec = "Cama profunda y seca, evitar corrientes de aire, chaqueta en terneros < 3 semanas."
        if edad_dias < 21 and t < 15:
            extra_g = math.ceil((15 - t) / 5) * 50
            rec += f" Sumar ~{extra_g} g/día de sustituto lácteo (+50 g por cada 5 °C bajo 15 °C)."
    elif t > TEMP_CRITICA_SUPERIOR_C:
        nivel = RIESGO if t < 32 else PELIGRO
        msg = f"Sobre la temperatura crítica superior ({TEMP_CRITICA_SUPERIOR_C:.0f} °C)."
        rec = "Sombra, ventilación y agua fresca."
    else:
        nivel, msg = OPTIMO, f"Dentro de la zona termoneutral ({tci:.1f}–{TEMP_CRITICA_SUPERIOR_C:.0f} °C)."
    return _resultado(
        "confort_termico", "Confort térmico (zona termoneutral)", t, "°C", nivel, msg, rec,
        ["temperatura_c"],
        "NRC (Penn State Extension); AHDB; Neves et al. 2025",
        temperatura_critica_inferior=round(tci, 1),
        usa_velocidad_aire=viento is not None,
        edad_dias=edad_dias,
    )


def indice_riesgo_patogenos(m: dict[str, float], edad_dias: int = EDAD_DIAS_POR_DEFECTO, **_ctx) -> dict[str, Any]:
    """Indicador ambiental heurístico (0–100) de condiciones que favorecen patógenos respiratorios."""
    t, hr = m["temperatura_c"], m["humedad_pct"]
    puntos = 0
    factores: list[str] = []

    if hr >= 80:
        puntos += 35
        factores.append(f"Humedad {hr:.0f} % (≥ 80 %): más supervivencia de aerosoles")
    elif hr >= 70:
        puntos += 15
        factores.append(f"Humedad {hr:.0f} % (70–80 %)")

    rocio = punto_de_rocio(t, hr)
    if t - rocio < 2:
        puntos += 25
        factores.append(f"Aire cerca de saturar (rocío {rocio:.1f} °C): condensación y camas húmedas")

    if t < temperatura_critica_inferior(edad_dias, m.get("viento_ms")):
        puntos += 15
        factores.append("Estrés por frío: menos energía para el sistema inmune")

    nh3 = m.get("nh3_ppm")
    if nh3 is not None:
        if nh3 >= 10:
            puntos += 25
            factores.append(f"Amoníaco {nh3:.0f} ppm (≥ 10): irrita las vías respiratorias")
        elif nh3 >= 5:
            puntos += 10
            factores.append(f"Amoníaco {nh3:.0f} ppm (5–10)")

    co2 = m.get("co2_ppm")
    if co2 is not None:
        if co2 >= 3000:
            puntos += 15
            factores.append(f"CO2 {co2:.0f} ppm: ventilación muy insuficiente")
        elif co2 >= 1540:
            puntos += 8
            factores.append(f"CO2 {co2:.0f} ppm: ventilación insuficiente")

    puntos = min(puntos, 100)
    if puntos >= 75:
        nivel, msg = PELIGRO, "Ambiente muy favorable a patógenos respiratorios."
    elif puntos >= 50:
        nivel, msg = RIESGO, "Ambiente favorable a patógenos respiratorios."
    elif puntos >= 25:
        nivel, msg = ATENCION, "Algunas condiciones favorecen patógenos."
    else:
        nivel, msg = OPTIMO, "Riesgo ambiental bajo."
    rec = "Mejorar ventilación sin corrientes, drenaje y recambio de cama." if puntos >= 25 else ""
    return _resultado(
        "riesgo_patogenos", "Riesgo ambiental de patógenos", puntos, "/100", nivel, msg, rec,
        ["temperatura_c", "humedad_pct"],
        "DAERA; Teagasc 2025; UW–Madison Extension (indicador heurístico del proyecto)",
        factores=factores,
        punto_rocio_c=round(rocio, 1),
    )


def indice_amoniaco(m: dict[str, float], **_ctx) -> dict[str, Any]:
    v = m["nh3_ppm"]
    if v >= 25:
        nivel, msg = PELIGRO, "Sobre el límite de exposición para personas (25 ppm)."
    elif v >= 10:
        nivel, msg = RIESGO, "Sobre 10 ppm: asociado a enfermedad respiratoria bovina."
    elif v >= 5:
        nivel, msg = ATENCION, "Aceptable, pero lo ideal es bajo 5 ppm."
    else:
        nivel, msg = OPTIMO, "Nivel recomendado (< 5 ppm)."
    rec = "Retirar cama sucia (orina) y aumentar ventilación." if v >= 5 else ""
    return _resultado(
        "amoniaco", "Calidad del aire: amoníaco", v, "ppm", nivel, msg, rec,
        ["nh3_ppm"], "UW–Madison Extension 2025; NIOSH",
    )


def indice_co2(m: dict[str, float], **_ctx) -> dict[str, Any]:
    v = m["co2_ppm"]
    if v >= 3000:
        nivel, msg = PELIGRO, "Sobre 3000 ppm: ventilación muy insuficiente."
    elif v >= 1540:
        nivel, msg = ATENCION, "Sobre 1540 ppm: mejorar la renovación de aire."
    else:
        nivel, msg = OPTIMO, "Renovación de aire adecuada."
    rec = "Abrir entradas de aire o aumentar el caudal de ventilación." if v >= 1540 else ""
    return _resultado(
        "co2", "Calidad del aire: CO2 (ventilación)", v, "ppm", nivel, msg, rec,
        ["co2_ppm"], "Recomendación industrial 1540 ppm; legislación finlandesa 3000 ppm",
    )


def indice_confort_acustico(m: dict[str, float], **_ctx) -> dict[str, Any]:
    v = m["ruido_db"]
    if v >= 85:
        nivel, msg = PELIGRO, "Ruido sobre 85 dB: no debe superarse en alojamientos."
    elif v > 70:
        nivel, msg = ATENCION, "Ruido sobre 70 dB: nivel problemático en granjas."
    else:
        nivel, msg = OPTIMO, "Ruido adecuado (≤ 70 dB)."
    rec = "Revisar ventiladores y maquinaria; evitar ruidos bruscos." if v > 70 else ""
    return _resultado(
        "confort_acustico", "Confort acústico", v, "dB", nivel, msg, rec,
        ["ruido_db"], "Animals 2023; Dimov et al. 2023 (Acoustics)",
    )


def indice_iluminacion(m: dict[str, float], hora_local: Optional[int] = None, **_ctx) -> dict[str, Any]:
    v = m["luz_pct"]
    en_horario = hora_local is not None and 9 <= hora_local < 17
    if en_horario and v < 10:
        nivel, msg = ATENCION, "Casi sin luz en horario diurno (9–17 h)."
        rec = "Encender iluminación: los terneros no deben estar en oscuridad de día."
    else:
        nivel, msg, rec = OPTIMO, "Iluminación adecuada para la hora.", ""
    return _resultado(
        "iluminacion", "Iluminación", v, "%", nivel, msg, rec,
        ["luz_pct"], "Directiva 2008/119/CE, anexo I",
    )


def indice_estado_cama(m: dict[str, float], **_ctx) -> dict[str, Any]:
    """HU-002 camas calientes: humedad medida en la paja (no la del aire)."""
    v = m["humedad_cama_pct"]
    if v >= 75:
        nivel, msg = RIESGO, "Cama mojada: favorece diarreas, neumonías y pérdida de calor del ternero."
        rec = "Recambio de paja ahora."
    elif v > 60:
        nivel, msg = ATENCION, "Cama húmeda: sobre el límite seguro del 60 %."
        rec = "Agregar paja seca y revisar drenaje y bebederos."
    else:
        nivel, msg, rec = OPTIMO, "Cama seca.", ""
    return _resultado(
        "estado_cama", "Estado de la cama (camas calientes)", v, "%", nivel, msg, rec,
        ["humedad_cama_pct"], "Umbrales del diseño del proyecto (HU-002): seguro ≤ 60 %, crítico ≥ 75 %",
    )


def indice_barro(m: dict[str, float], **_ctx) -> dict[str, Any]:
    """Índice de liquidez de Atterberg: IL = (w - LP) / (LL - LP).

    w es la humedad del suelo que entrega el sensor de agua (humedad_suelo_pct, % sobre masa
    seca). IL < 0: semisólido; 0-1: plástico (barro); >= 1: sobre el límite líquido (lodo fluido).
    """
    w = m["humedad_suelo_pct"]
    ip = LIMITE_LIQUIDO_PCT - LIMITE_PLASTICO_PCT
    il = (w - LIMITE_PLASTICO_PCT) / ip
    if il >= 1.0:
        nivel = PELIGRO
        msg = f"Barro líquido: la humedad del suelo supera el límite líquido ({LIMITE_LIQUIDO_PCT:.0f} %)."
        rec = "Sacar a los terneros de la zona, drenar y reponer material firme (grava o paja seca)."
    elif il >= 0.5:
        nivel, msg = RIESGO, "Barro: el suelo está muy blando (índice de liquidez ≥ 0,5)."
        rec = "Drenar el corral y cubrir con cama seca o material firme."
    elif il >= 0.25:
        nivel, msg = ATENCION, "Suelo blando: empieza a formarse barro (índice de liquidez ≥ 0,25)."
        rec = "Revisar drenaje y bebederos; agregar cama seca en la zona húmeda."
    else:
        nivel, msg, rec = OPTIMO, "Suelo firme.", ""
    return _resultado(
        "barro", "Índice de barro (límites de Atterberg)", il, "", nivel, msg, rec,
        ["humedad_suelo_pct"], "Atterberg (1911); ASTM D4318. Cortes 0,25 / 0,5 / 1,0: decisión del proyecto",
    )


IndiceFn = Callable[..., dict[str, Any]]

# (id, nombre, variables requeridas, función)
INDICES: list[tuple[str, str, tuple[str, ...], IndiceFn]] = [
    ("ith", "Índice de temperatura y humedad (ITH/THI)", ("temperatura_c", "humedad_pct"), indice_ith),
    ("confort_termico", "Confort térmico (zona termoneutral)", ("temperatura_c",), indice_confort_termico),
    ("riesgo_patogenos", "Riesgo ambiental de patógenos", ("temperatura_c", "humedad_pct"), indice_riesgo_patogenos),
    ("amoniaco", "Calidad del aire: amoníaco", ("nh3_ppm",), indice_amoniaco),
    ("co2", "Calidad del aire: CO2 (ventilación)", ("co2_ppm",), indice_co2),
    ("confort_acustico", "Confort acústico", ("ruido_db",), indice_confort_acustico),
    ("iluminacion", "Iluminación", ("luz_pct",), indice_iluminacion),
    ("estado_cama", "Estado de la cama (camas calientes)", ("humedad_cama_pct",), indice_estado_cama),
    ("barro", "Índice de barro (límites de Atterberg)", ("humedad_suelo_pct",), indice_barro),
]


def calcular_indices(
    mediciones: dict[str, float],
    edad_dias: int = EDAD_DIAS_POR_DEFECTO,
    hora_local: Optional[int] = None,
) -> list[dict[str, Any]]:
    """Calcula solo los índices cuyos sensores están presentes en la lectura."""
    resultados = []
    for _id, _nombre, requiere, fn in INDICES:
        if all(v in mediciones for v in requiere):
            resultados.append(fn(mediciones, edad_dias=edad_dias, hora_local=hora_local))
    return resultados


def indices_pendientes(mediciones: dict[str, float]) -> list[dict[str, Any]]:
    """Índices que se activarían agregando sensores (para mostrarlo en la app)."""
    pendientes = []
    for id_, nombre, requiere, _fn in INDICES:
        faltan = [v for v in requiere if v not in mediciones]
        if faltan:
            pendientes.append({"id": id_, "nombre": nombre, "faltan": faltan})
    return pendientes


def nivel_maximo(indices: list[dict[str, Any]]) -> str:
    if not indices:
        return OPTIMO
    return max((i["nivel"] for i in indices), key=lambda n: ORDEN_NIVEL.get(n, 0))
