from django.db import models


class Rol(models.Model):
    nombre = models.CharField(unique=True, max_length=50)
    descripcion = models.TextField(blank=True, null=True)

    class Meta:
        db_table = 'rol'

    def __str__(self):
        return self.nombre


class Usuario(models.Model):
    rol = models.ForeignKey(Rol, models.DO_NOTHING)
    nombre = models.CharField(max_length=100)
    email = models.CharField(unique=True, max_length=150)
    password_hash = models.CharField(max_length=255)
    activo = models.BooleanField(default=True)

    class Meta:
        db_table = 'usuario'

    def __str__(self):
        return f"{self.nombre} ({self.email})"


class RegistroOffline(models.Model):
    id = models.BigAutoField(primary_key=True)
    usuario = models.ForeignKey(Usuario, models.DO_NOTHING)
    fecha_creacion = models.DateTimeField()
    sincronizado = models.BooleanField(default=False)

    class Meta:
        db_table = 'registro_offline'


class EventoSanitario(models.Model):
    id = models.BigAutoField(primary_key=True)
    registro_offline = models.ForeignKey(RegistroOffline, models.SET_NULL, blank=True, null=True)
    fecha_hora = models.DateTimeField()
    descripcion = models.TextField()
    gravedad = models.CharField(max_length=20)

    class Meta:
        db_table = 'evento_sanitario'


class CollarRfid(models.Model):
    codigo = models.CharField(unique=True, max_length=64)
    activo = models.BooleanField(default=True)

    class Meta:
        db_table = 'collar_rfid'


class Animal(models.Model):
    id = models.BigAutoField(primary_key=True)
    evento_sanitario = models.ForeignKey(EventoSanitario, models.SET_NULL, blank=True, null=True)
    collar_rfid = models.OneToOneField(CollarRfid, models.SET_NULL, blank=True, null=True)
    fecha_nacimiento = models.DateField()
    estado = models.CharField(max_length=30)

    class Meta:
        db_table = 'animal'


class Sensor(models.Model):
    ubicacion = models.CharField(max_length=100)
    tipo = models.CharField(max_length=50)
    estado = models.CharField(max_length=30, default='ACTIVO')

    class Meta:
        db_table = 'sensor'

    def __str__(self):
        return f"{self.tipo} - {self.ubicacion}"


class LecturaSensor(models.Model):
    id = models.BigAutoField(primary_key=True)
    sensor = models.ForeignKey(Sensor, models.CASCADE)
    valor = models.DecimalField(max_digits=10, decimal_places=2)
    unidad = models.CharField(max_length=20)
    fecha_hora = models.DateTimeField()

    class Meta:
        db_table = 'lectura_sensor'


class Alerta(models.Model):
    id = models.BigAutoField(primary_key=True)
    sensor = models.ForeignKey(Sensor, models.CASCADE)
    lectura_sensor = models.ForeignKey(LecturaSensor, models.SET_NULL, blank=True, null=True)
    tipo_alerta = models.CharField(max_length=50)
    nivel = models.CharField(max_length=20)
    fecha_hora = models.DateTimeField()
    mensaje = models.TextField()
    estado_lectura = models.CharField(max_length=30, default='PENDIENTE')

    class Meta:
        db_table = 'alerta'


class Tratamiento(models.Model):
    id = models.BigAutoField(primary_key=True)
    evento_sanitario = models.ForeignKey(EventoSanitario, models.CASCADE)
    medicamento = models.CharField(max_length=100)
    dosis = models.CharField(max_length=50)
    fecha_inicio = models.DateField()
    fecha_fin = models.DateField(blank=True, null=True)
    bloqueo_leche = models.BooleanField(default=False)

    class Meta:
        db_table = 'tratamiento'


class ConfiguracionCorral(models.Model):
    """
    Datos de cada corral que cambian los índices de salud. Hoy: la edad típica de los terneros,
    que define la zona termoneutral (los umbrales científicos son fijos y documentados).
    Lo edita quien tiene el permiso `editar_umbrales` (administrador o veterinario).
    """
    corral_id = models.PositiveSmallIntegerField(unique=True)
    nombre = models.CharField(max_length=100, blank=True, default='')
    edad_dias = models.PositiveSmallIntegerField(default=14)
    actualizado_en = models.DateTimeField(auto_now=True)
    actualizado_por = models.CharField(max_length=150, blank=True, default='')

    class Meta:
        db_table = 'configuracion_corral'
        ordering = ['corral_id']

    def __str__(self):
        return f"Corral {self.corral_id} ({self.edad_dias} días)"


# ----------------------------------------------------------------------------
# Reportes ambientales
# Firebase guarda la telemetría cruda solo DIAS_RETENCION_TELEMETRIA días (plan gratuito).
# Antes de borrarla, Django la consolida en resúmenes por hora, que ocupan muy poco
# (9 variables x 24 h x 365 días ~ 80.000 filas por corral al año) y permiten reportes
# de días, semanas, meses y años.
# ----------------------------------------------------------------------------
ORIGENES_RESUMEN = [('nodo', 'Nodo (real o simulador)'), ('demo', 'Histórico de demostración')]


class ResumenAmbientalHora(models.Model):
    """Mínimo, máximo, suma y cantidad de lecturas de una variable, en un corral, durante una hora (UTC)."""
    corral_id = models.PositiveSmallIntegerField(db_index=True)
    hora = models.DateTimeField(db_index=True)
    variable = models.CharField(max_length=40)  # clave de indices.VARIABLES o "ith"
    origen = models.CharField(max_length=8, choices=ORIGENES_RESUMEN, default='nodo')
    n = models.PositiveIntegerField(default=0)
    suma = models.FloatField(default=0.0)
    minimo = models.FloatField()
    maximo = models.FloatField()

    class Meta:
        db_table = 'resumen_ambiental_hora'
        constraints = [
            models.UniqueConstraint(fields=['corral_id', 'hora', 'variable', 'origen'], name='uniq_resumen_hora'),
        ]
        indexes = [models.Index(fields=['corral_id', 'origen', 'hora'])]

    def __str__(self):
        return f"Corral {self.corral_id} {self.variable} {self.hora:%Y-%m-%d %H}h"


class ResumenNivelHora(models.Model):
    """Cuántas lecturas de esa hora quedaron en cada nivel de salud (el peor índice de cada lectura)."""
    corral_id = models.PositiveSmallIntegerField(db_index=True)
    hora = models.DateTimeField(db_index=True)
    origen = models.CharField(max_length=8, choices=ORIGENES_RESUMEN, default='nodo')
    optimo = models.PositiveIntegerField(default=0)
    atencion = models.PositiveIntegerField(default=0)
    riesgo = models.PositiveIntegerField(default=0)
    peligro = models.PositiveIntegerField(default=0)

    class Meta:
        db_table = 'resumen_nivel_hora'
        constraints = [
            models.UniqueConstraint(fields=['corral_id', 'hora', 'origen'], name='uniq_nivel_hora'),
        ]


class EstadoConsolidacion(models.Model):
    """Cursor de la consolidación: hasta qué `recibido_ms` de Firebase ya se resumió."""
    clave = models.CharField(max_length=40, unique=True)
    valor_ms = models.BigIntegerField(default=0)
    actualizado_en = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = 'estado_consolidacion'
