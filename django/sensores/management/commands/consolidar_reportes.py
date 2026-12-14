"""
Resume la telemetría nueva de Firebase en los resúmenes por hora que usan los reportes.

    python manage.py consolidar_reportes

También lo hacen purgar_telemetria (antes de borrar) y los endpoints de reportes (como máximo cada minuto).
"""
from django.core.management.base import BaseCommand

from sensores.reportes import consolidar_telemetria


class Command(BaseCommand):
    help = "Consolida la telemetría de Firebase en resúmenes por hora para los reportes ambientales."

    def add_arguments(self, parser):
        parser.add_argument("--max", type=int, default=500000, help="máximo de registros a leer")

    def handle(self, *args, **opts):
        r = consolidar_telemetria(max_lecturas=opts["max"])
        self.stdout.write(self.style.SUCCESS(
            f"Registros leídos: {r['leidas']} | lecturas resumidas: {r['sumadas']} | cursor: {r['cursor']}"))
