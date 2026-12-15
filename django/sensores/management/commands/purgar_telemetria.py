"""
Borra de Firebase la telemetría más antigua que N días (plan Spark: 1 GB de almacenamiento).
Se ejecuta a diario (tarea programada del servidor o servicio `mantenimiento` de docker-compose).

    python manage.py purgar_telemetria            # usa DIAS_RETENCION_TELEMETRIA (60 por defecto)
    python manage.py purgar_telemetria --dias 30 --simular

Estimación: un nodo cada 30 s envía ~2.900 lecturas/día de ~0,5 KB = ~1,4 MB/día;
con 60 días de retención ~85 MB por nodo: caben ~10 nodos en el plan gratuito.
"""
import time

from django.conf import settings
from django.core.management.base import BaseCommand
from firebase_admin import db as fb_db


class Command(BaseCommand):
    help = "Elimina de Firebase la telemetría más antigua que el período de retención."

    def add_arguments(self, parser):
        parser.add_argument("--dias", type=int, default=settings.DIAS_RETENCION_TELEMETRIA)
        parser.add_argument("--simular", action="store_true")

    def handle(self, *args, **opts):
        if not opts["simular"]:
            # Antes de borrar, todo lo crudo queda resumido para los reportes (días, semanas, meses, años).
            from django.core.management.base import CommandError
            from sensores.reportes import consolidar_telemetria
            try:
                r = consolidar_telemetria(max_lecturas=10_000_000)
            except Exception as exc:
                raise CommandError(f"No se borró nada: falló la consolidación para reportes ({exc}).")
            self.stdout.write(f"Consolidadas para reportes: {r['sumadas']} lecturas.")
        limite_ms = int((time.time() - opts["dias"] * 86400) * 1000)
        ref = fb_db.reference("telemetria")
        total = 0
        while True:
            lote = ref.order_by_child("recibido_ms").end_at(limite_ms).limit_to_first(500).get() or {}
            if not lote:
                break
            total += len(lote)
            if opts["simular"]:
                break
            ref.update({clave: None for clave in lote})
        accion = "se borrarían (al menos)" if opts["simular"] else "borradas"
        self.stdout.write(self.style.SUCCESS(f"Lecturas anteriores a {opts['dias']} días {accion}: {total}"))
