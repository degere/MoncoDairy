"""
Reportes ambientales para el administrador.

1. Consolidación: la telemetría cruda de Firebase (que se borra a los DIAS_RETENCION_TELEMETRIA días)
   se resume por corral, variable y hora en ResumenAmbientalHora / ResumenNivelHora.
   Avanza con un cursor por `recibido_ms`, así cada lectura se suma una sola vez.
2. Disponibilidad: un período (día, semana, mes, año) solo se ofrece si los datos guardados
   cubren todo ese lapso y hay datos dentro de él.
3. Reporte: mínimo, promedio y máximo por variable (y del ITH), serie por hora / día / mes,
   porcentaje del tiempo en cada nivel de salud y horas con condiciones de riesgo.
"""
from __future__ import annotations

import csv
import io
import logging
from collections import defaultdict
from datetime import datetime, timedelta
from datetime import timezone as dt_tz
from typing import Any, Iterable, Optional

from django.db import transaction
from django.db.models import Max, Min, Sum
from django.utils import timezone

from .indices import ATENCION, OPTIMO, PELIGRO, RIESGO, VARIABLES, temperatura_critica_inferior
from .models import EstadoConsolidacion, ResumenAmbientalHora, ResumenNivelHora

logger = logging.getLogger(__name__)

CLAVE_CURSOR = "telemetria"
LOTE_FIREBASE = 500

PERIODOS: dict[str, dict[str, Any]] = {
    "dia": {"nombre": "Último día", "duracion": timedelta(days=1), "granularidad": "hora"},
    "semana": {"nombre": "Última semana", "duracion": timedelta(days=7), "granularidad": "dia"},
    "mes": {"nombre": "Último mes", "duracion": timedelta(days=30), "granularidad": "dia"},
    "anio": {"nombre": "Último año", "duracion": timedelta(days=365), "granularidad": "mes"},
}
# Margen para que una hora parcial al inicio no deje fuera un período completo.
TOLERANCIA = timedelta(hours=1)

VARIABLES_REPORTE: dict[str, dict[str, Any]] = {
    "ith": {"nombre": "Índice de temperatura y humedad (ITH)", "unidad": ""},
    **{k: {"nombre": v["nombre"], "unidad": v["unidad"]} for k, v in VARIABLES.items()},
}
CAMPO_NIVEL = {OPTIMO: "optimo", ATENCION: "atencion", RIESGO: "riesgo", PELIGRO: "peligro"}
MESES = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]


def _hora_utc(ms: int) -> datetime:
    return datetime.fromtimestamp(ms / 1000, tz=dt_tz.utc).replace(minute=0, second=0, microsecond=0)


# ----------------------------------------------------------------------------
# 1. Consolidación
# ----------------------------------------------------------------------------
def acumular_lecturas(lecturas: Iterable[dict[str, Any]], origen: str = "nodo") -> int:
    """Suma lecturas ya validadas (formato de validar_registro_telemetria) a los resúmenes por hora."""
    valores: dict[tuple, list] = {}
    niveles: dict[tuple, dict[str, int]] = defaultdict(lambda: defaultdict(int))
    total = 0
    for lec in lecturas:
        ms = lec.get("medido_ms") or lec.get("recibido_ms")
        if not ms:
            continue
        hora = _hora_utc(int(ms))
        corral = int(lec.get("corral_id") or 1)
        medidas = {k: float(v) for k, v in (lec.get("mediciones") or {}).items() if k in VARIABLES}
        ith = next((i.get("valor") for i in lec.get("indices") or [] if i.get("id") == "ith"), None)
        if ith is not None:
            medidas["ith"] = float(ith)
        if not medidas:
            continue
        total += 1
        for var, val in medidas.items():
            acc = valores.get((corral, hora, var))
            if acc is None:
                valores[(corral, hora, var)] = [1, val, val, val]
            else:
                acc[0] += 1
                acc[1] += val
                acc[2] = min(acc[2], val)
                acc[3] = max(acc[3], val)
        niveles[(corral, hora)][lec.get("nivel_general") or OPTIMO] += 1

    with transaction.atomic():
        for (corral, hora, var), (n, suma, mn, mx) in valores.items():
            fila, creada = ResumenAmbientalHora.objects.select_for_update().get_or_create(
                corral_id=corral, hora=hora, variable=var, origen=origen,
                defaults={"n": n, "suma": suma, "minimo": mn, "maximo": mx},
            )
            if not creada:
                fila.n += n
                fila.suma += suma
                fila.minimo = min(fila.minimo, mn)
                fila.maximo = max(fila.maximo, mx)
                fila.save(update_fields=["n", "suma", "minimo", "maximo"])
        for (corral, hora), conteo in niveles.items():
            fila, _ = ResumenNivelHora.objects.select_for_update().get_or_create(
                corral_id=corral, hora=hora, origen=origen)
            for nivel, n in conteo.items():
                campo = CAMPO_NIVEL.get(nivel, "optimo")
                setattr(fila, campo, getattr(fila, campo) + n)
            fila.save()
    return total


def consolidar_telemetria(servicio=None, max_lecturas: int = 50000) -> dict[str, int]:
    """Lee de Firebase lo llegado después del cursor y lo resume. Devuelve cuántas lecturas sumó."""
    from .firebase_service import FirebaseService, validar_registro_telemetria

    servicio = servicio or FirebaseService()
    estado, _ = EstadoConsolidacion.objects.get_or_create(clave=CLAVE_CURSOR)
    cursor = estado.valor_ms
    leidas = sumadas = 0
    while leidas < max_lecturas:
        crudos = servicio._leer_desde_recibido(cursor, LOTE_FIREBASE)
        if not crudos:
            break
        validas, maximo = [], cursor
        for clave, raw in crudos.items():
            if isinstance(raw, dict) and isinstance(raw.get("recibido_ms"), (int, float)):
                maximo = max(maximo, int(raw["recibido_ms"]))
            lec = validar_registro_telemetria(clave, raw)
            if lec is not None:
                validas.append(lec)
        if maximo <= cursor:  # registros sin recibido_ms: no se puede avanzar más
            break
        sumadas += acumular_lecturas(validas)
        leidas += len(crudos)
        cursor = maximo
        estado.valor_ms = cursor
        estado.save(update_fields=["valor_ms", "actualizado_en"])
        if len(crudos) < LOTE_FIREBASE:
            break
    return {"leidas": leidas, "sumadas": sumadas, "cursor": cursor}


def consolidar_si_corresponde(min_segundos: int = 60) -> Optional[str]:
    """Consolida antes de un reporte (como máximo una vez por minuto). Devuelve un aviso si falló."""
    estado = EstadoConsolidacion.objects.filter(clave=CLAVE_CURSOR).first()
    if estado and estado.valor_ms and (timezone.now() - estado.actualizado_en).total_seconds() < min_segundos:
        return None
    try:
        consolidar_telemetria(max_lecturas=20000)
        if estado:
            estado.refresh_from_db()
            estado.save(update_fields=["actualizado_en"])
        return None
    except Exception as exc:  # sin Firebase el reporte sigue con lo ya consolidado
        logger.warning("No se pudo consolidar la telemetría antes del reporte: %s", exc)
        return "No se pudo leer Firebase en este momento: el reporte usa los datos ya consolidados."


# ----------------------------------------------------------------------------
# 2. Disponibilidad
# ----------------------------------------------------------------------------
def _filtrar(qs, corrales: Optional[list[int]], incluir_demo: bool):
    if corrales is not None:
        qs = qs.filter(corral_id__in=corrales)
    if not incluir_demo:
        qs = qs.filter(origen="nodo")
    return qs


def corrales_con_datos(incluir_demo: bool = True) -> list[int]:
    qs = _filtrar(ResumenAmbientalHora.objects.all(), None, incluir_demo)
    return sorted(set(qs.values_list("corral_id", flat=True).distinct()))


def disponibilidad(corrales: Optional[list[int]], incluir_demo: bool = True,
                   ahora: Optional[datetime] = None) -> dict[str, Any]:
    ahora = ahora or timezone.now()
    rango = _filtrar(ResumenAmbientalHora.objects.all(), corrales, incluir_demo).aggregate(
        primera=Min("hora"), ultima=Max("hora"))
    primera, ultima = rango["primera"], rango["ultima"]
    periodos = []
    for clave, p in PERIODOS.items():
        if primera is None:
            disponible, motivo = False, "Aún no hay datos consolidados."
        else:
            inicio = ahora - p["duracion"]
            cubre = primera <= inicio + TOLERANCIA
            reciente = ultima >= inicio
            disponible = cubre and reciente
            if not cubre:
                falta = (primera - inicio - TOLERANCIA)
                dias = falta.days + (1 if falta.seconds else 0)
                motivo = (f"Los datos empiezan el {timezone.localtime(primera):%d-%m-%Y %H:%M}; "
                          f"faltan {dias} día(s) de registros para cubrir este período.")
            elif not reciente:
                motivo = "No hay lecturas dentro de este período."
            else:
                motivo = ""
        periodos.append({"id": clave, "nombre": p["nombre"], "granularidad": p["granularidad"],
                         "disponible": disponible, "motivo": motivo})
    return {
        "primera": primera.isoformat() if primera else None,
        "ultima": ultima.isoformat() if ultima else None,
        "periodos": periodos,
    }


# ----------------------------------------------------------------------------
# 3. Reporte
# ----------------------------------------------------------------------------
def _cubeta(hora_utc: datetime, granularidad: str) -> datetime:
    local = timezone.localtime(hora_utc)
    if granularidad == "hora":
        return local.replace(minute=0, second=0, microsecond=0)
    if granularidad == "dia":
        return local.replace(hour=0, minute=0, second=0, microsecond=0)
    return local.replace(day=1, hour=0, minute=0, second=0, microsecond=0)


def _etiqueta(t: datetime, granularidad: str) -> str:
    if granularidad == "hora":
        return t.strftime("%d-%m %H:00")
    if granularidad == "dia":
        return t.strftime("%d-%m")
    return f"{MESES[t.month - 1]} {t.year}"


def _hallazgos_reglas(edad_dias: int) -> list[tuple]:
    tci = temperatura_critica_inferior(edad_dias)
    return [
        ("ith", "maximo", 72, "con ITH de 72 o más (estrés por calor)", RIESGO),
        ("ith", "maximo", 78, "con ITH de 78 o más (emergencia por calor)", PELIGRO),
        ("temperatura_c", "minimo_bajo", tci, f"bajo la temperatura crítica inferior ({tci:.0f} °C)", ATENCION),
        ("nh3_ppm", "maximo", 25, "con amoníaco de 25 ppm o más", RIESGO),
        ("co2_ppm", "maximo", 3000, "con CO2 de 3000 ppm o más (ventilación insuficiente)", RIESGO),
        ("humedad_cama_pct", "maximo", 75, "con cama húmeda (75 % o más)", RIESGO),
        ("ruido_db", "maximo", 85, "con ruido de 85 dB o más", RIESGO),
    ]


def generar_reporte(periodo: str, corrales: Optional[list[int]], incluir_demo: bool = True,
                    ahora: Optional[datetime] = None, edad_dias: int = 14) -> dict[str, Any]:
    p = PERIODOS[periodo]
    gran = p["granularidad"]
    ahora = ahora or timezone.now()
    desde = ahora - p["duracion"]
    desde_hora = desde.replace(minute=0, second=0, microsecond=0)

    filas = _filtrar(ResumenAmbientalHora.objects.filter(hora__gte=desde_hora, hora__lte=ahora),
                     corrales, incluir_demo).values_list("corral_id", "hora", "variable", "n", "suma", "minimo", "maximo")

    por_var: dict[str, dict[datetime, list]] = defaultdict(dict)
    total_var: dict[str, list] = {}
    horas_con_datos: set[datetime] = set()
    corrales_vistos: set[int] = set()
    reglas = _hallazgos_reglas(edad_dias)
    horas_regla: dict[int, set] = defaultdict(set)

    for corral, hora, var, n, suma, mn, mx in filas:
        corrales_vistos.add(corral)
        horas_con_datos.add(hora)
        c = _cubeta(hora, gran)
        for destino in (por_var[var].setdefault(c, [0, 0.0, mn, mx]), total_var.setdefault(var, [0, 0.0, mn, mx])):
            destino[0] += n
            destino[1] += suma
            destino[2] = min(destino[2], mn)
            destino[3] = max(destino[3], mx)
        for i, (rvar, tipo, umbral, _txt, _niv) in enumerate(reglas):
            if rvar == var and ((tipo == "maximo" and mx >= umbral) or (tipo == "minimo_bajo" and mn < umbral)):
                horas_regla[i].add(hora)

    variables = []
    for var in VARIABLES_REPORTE:
        if var not in total_var:
            continue
        n, suma, mn, mx = total_var[var]
        serie = [
            {"t": c.isoformat(), "etiqueta": _etiqueta(c, gran), "min": round(v[2], 1),
             "promedio": round(v[1] / v[0], 1), "max": round(v[3], 1), "lecturas": v[0]}
            for c, v in sorted(por_var[var].items())
        ]
        variables.append({"clave": var, **VARIABLES_REPORTE[var], "min": round(mn, 1),
                          "promedio": round(suma / n, 1), "max": round(mx, 1), "lecturas": n, "serie": serie})

    niv = _filtrar(ResumenNivelHora.objects.filter(hora__gte=desde_hora, hora__lte=ahora), corrales, incluir_demo
                   ).aggregate(optimo=Sum("optimo"), atencion=Sum("atencion"), riesgo=Sum("riesgo"), peligro=Sum("peligro"))
    niv = {k: v or 0 for k, v in niv.items()}
    total_niv = sum(niv.values())
    niveles = {
        k.upper(): {"lecturas": v, "porcentaje": round(100 * v / total_niv, 1) if total_niv else 0.0}
        for k, v in niv.items()
    }

    horas_periodo = int(p["duracion"].total_seconds() // 3600)
    hallazgos = [
        {"nivel": niv_r, "horas": len(horas_regla[i]), "texto": f"{len(horas_regla[i])} hora(s) {txt}"}
        for i, (_v, _t, _u, txt, niv_r) in enumerate(reglas) if horas_regla[i]
    ]
    return {
        "periodo": periodo,
        "nombre": p["nombre"],
        "granularidad": gran,
        "desde": timezone.localtime(desde).isoformat(),
        "hasta": timezone.localtime(ahora).isoformat(),
        "corrales": sorted(corrales_vistos),
        "incluye_demo": incluir_demo,
        "horas_periodo": horas_periodo,
        "horas_con_datos": len(horas_con_datos),
        "cobertura_pct": round(min(100.0, 100 * len(horas_con_datos) / horas_periodo), 1),
        "lecturas": max((v["lecturas"] for v in variables), default=0),
        "niveles": niveles,
        "hallazgos": hallazgos,
        "variables": variables,
    }


def reporte_a_csv(reporte: dict[str, Any]) -> str:
    """CSV con punto y coma (lo abre bien Excel en configuración chilena)."""
    salida = io.StringIO()
    w = csv.writer(salida, delimiter=";")
    w.writerow(["Reporte ambiental MoncoDairy", reporte["nombre"]])
    w.writerow(["Desde", reporte["desde"], "Hasta", reporte["hasta"]])
    w.writerow(["Corrales", ", ".join(map(str, reporte["corrales"])) or "-",
                "Cobertura %", str(reporte["cobertura_pct"]).replace(".", ",")])
    if reporte["incluye_demo"]:
        w.writerow(["Incluye histórico de demostración"])
    w.writerow([])
    w.writerow(["Período", "Variable", "Unidad", "Mínimo", "Promedio", "Máximo", "Lecturas"])
    for var in reporte["variables"]:
        for punto in var["serie"]:
            w.writerow([punto["etiqueta"], var["nombre"], var["unidad"],
                        *(str(punto[k]).replace(".", ",") for k in ("min", "promedio", "max")), punto["lecturas"]])
    w.writerow([])
    w.writerow(["Nivel de salud", "Lecturas", "% del tiempo"])
    for nivel, d in reporte["niveles"].items():
        w.writerow([nivel, d["lecturas"], str(d["porcentaje"]).replace(".", ",")])
    for h in reporte["hallazgos"]:
        w.writerow(["Hallazgo", h["texto"]])
    return "﻿" + salida.getvalue()
