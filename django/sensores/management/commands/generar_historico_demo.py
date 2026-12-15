"""
Genera un histórico ambiental de DEMOSTRACIÓN (resúmenes por hora) para presentar los reportes
de meses y años sin haber tenido el nodo instalado tanto tiempo.

    python manage.py generar_historico_demo                 # 400 días, corrales 1, 2 y 3
    python manage.py generar_historico_demo --dias 120 --corrales 2
    python manage.py generar_historico_demo --borrar        # elimina todo lo de demostración

Los datos quedan marcados con origen="demo": nunca se mezclan con los reales sin avisar
(la app y el CSV indican "incluye histórico de demostración" y se pueden excluir con demo=0).
El histórico termina donde empiezan los datos reales de cada corral.
Clima: Los Lagos (sur de Chile), con estaciones, ciclo diario, olas de calor en verano,
heladas y camas húmedas en invierno.
"""
import math
import random
from datetime import timedelta

from django.core.management.base import BaseCommand
from django.db import transaction
from django.db.models import Min
from django.utils import timezone

from sensores.indices import VARIABLES, calcular_indices, calcular_ith, nivel_maximo
from sensores.models import ResumenAmbientalHora, ResumenNivelHora

PERFIL_ARDUINO = ["temperatura_c", "humedad_pct", "luz_pct"]
LECTURAS_HORA = 120  # un nodo cada 30 s
DISPERSION = {"temperatura_c": 0.6, "humedad_pct": 2.0, "luz_pct": 6, "ruido_db": 6, "nh3_ppm": 1.5,
              "co2_ppm": 120, "viento_ms": 0.6, "humedad_cama_pct": 1.0, "temperatura_cama_c": 0.4}
CAMPO = {"OPTIMO": "optimo", "ATENCION": "atencion", "RIESGO": "riesgo", "PELIGRO": "peligro"}


def _clima_hora(t_local, rnd: random.Random, estado: dict, corral: int) -> dict:
    doy = t_local.timetuple().tm_yday
    h = t_local.hour
    invierno = (1 - math.cos(2 * math.pi * (doy - 15) / 365)) / 2   # 0 en enero, 1 en julio
    if h == 0 or "anomalia" not in estado:
        estado["anomalia"] = 0.7 * estado.get("anomalia", 0.0) + rnd.gauss(0, 1.6)
        estado["ola_calor"] = invierno < 0.25 and rnd.random() < 0.06
        estado["helada"] = invierno > 0.7 and rnd.random() < 0.10
        estado["cama_mojada"] = invierno > 0.5 and rnd.random() < 0.12
        estado["aire_malo"] = invierno > 0.6 and rnd.random() < 0.08
    media = 15.5 - 8.5 * invierno + estado["anomalia"] + (1.5 if corral == 3 else 0.0)
    amplitud = 7.0 - 3.0 * invierno
    temp = media + amplitud * math.sin((h - 9) / 24 * 2 * math.pi)
    if estado["ola_calor"]:
        temp += 9.0 * max(0.0, math.sin((h - 8) / 14 * math.pi))
    if estado["helada"]:
        temp -= 4.0
    hum = min(97.0, max(35.0, 68 + 9 * invierno - 2.0 * (temp - media) + (12 if estado["cama_mojada"] else 0)))
    amanecer, atardecer = 6.2 + 2.4 * invierno, 21.5 - 3.8 * invierno
    luz = 85 * math.sin((h - amanecer) / (atardecer - amanecer) * math.pi) if amanecer <= h <= atardecer else 0.0
    activo = 1.0 if 7 <= h <= 19 else 0.0
    cama = 45 + 18 * invierno + (22 if estado["cama_mojada"] else 0)
    return {
        "temperatura_c": temp,
        "humedad_pct": hum,
        "luz_pct": max(0.0, luz),
        "ruido_db": 50 + 7 * activo + (30 if activo and rnd.random() < 0.02 else 0),
        "nh3_ppm": (2.5 + 3.5 * invierno + (20 if estado["aire_malo"] else 0)) * (0.6 if corral == 3 else 1.0),
        "co2_ppm": 750 + 500 * invierno + (2400 if estado["aire_malo"] and not activo else 0),
        "viento_ms": max(0.1, 1.6 - 0.8 * invierno + rnd.gauss(0, 0.3)),
        "humedad_cama_pct": min(95.0, cama),
        "temperatura_cama_c": temp + 2.5,
    }


class Command(BaseCommand):
    help = "Genera (o borra) un histórico ambiental de demostración para los reportes."

    def add_arguments(self, parser):
        parser.add_argument("--dias", type=int, default=400)
        parser.add_argument("--corrales", type=int, nargs="+", default=[1, 2, 3])
        parser.add_argument("--borrar", action="store_true")

    def handle(self, *args, **opts):
        if opts["borrar"]:
            n1, _ = ResumenAmbientalHora.objects.filter(origen="demo").delete()
            n2, _ = ResumenNivelHora.objects.filter(origen="demo").delete()
            self.stdout.write(self.style.SUCCESS(f"Histórico de demostración eliminado ({n1 + n2} filas)."))
            return

        ahora = timezone.now().replace(minute=0, second=0, microsecond=0)
        for corral in opts["corrales"]:
            reales = ResumenAmbientalHora.objects.filter(corral_id=corral, origen="nodo").aggregate(p=Min("hora"))["p"]
            hasta = min(reales, ahora) if reales else ahora
            desde = hasta - timedelta(days=opts["dias"])
            variables = PERFIL_ARDUINO if corral == 1 else list(DISPERSION)
            rnd, estado = random.Random(1000 + corral), {}
            filas, niveles = [], []
            t = desde
            while t < hasta:
                local = timezone.localtime(t)
                m = _clima_hora(local, rnd, estado, corral)
                med = {k: m[k] for k in variables}
                med["ith"] = calcular_ith(med["temperatura_c"], med["humedad_pct"])
                for var, val in med.items():
                    d = DISPERSION.get(var, 1.0)
                    lim = VARIABLES.get(var, {"min": -1e9, "max": 1e9})  # respeta el rango físico del sensor
                    mn, mx = max(lim["min"], val - d), min(lim["max"], val + d)
                    val = min(max(val, mn), mx)
                    filas.append(ResumenAmbientalHora(
                        corral_id=corral, hora=t, variable=var, origen="demo", n=LECTURAS_HORA,
                        suma=val * LECTURAS_HORA, minimo=mn, maximo=mx))
                nivel = nivel_maximo(calcular_indices({k: med[k] for k in variables}, hora_local=local.hour))
                niveles.append(ResumenNivelHora(corral_id=corral, hora=t, origen="demo",
                                                **{CAMPO.get(nivel, "optimo"): LECTURAS_HORA}))
                t += timedelta(hours=1)
            with transaction.atomic():
                ResumenAmbientalHora.objects.filter(corral_id=corral, origen="demo").delete()
                ResumenNivelHora.objects.filter(corral_id=corral, origen="demo").delete()
                ResumenAmbientalHora.objects.bulk_create(filas, batch_size=5000)
                ResumenNivelHora.objects.bulk_create(niveles, batch_size=5000)
            self.stdout.write(self.style.SUCCESS(
                f"Corral {corral}: {len(niveles)} horas de demostración ({timezone.localtime(desde):%d-%m-%Y} "
                f"a {timezone.localtime(hasta):%d-%m-%Y %H:%M}), {len(filas)} resúmenes."))
