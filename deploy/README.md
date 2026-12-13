# Despliegue en producción — MoncoDairy

Arquitectura (de la medición a la decisión):

```
Nodo ESP8266 ──(HTTPS, cuenta propia)──> Firebase Realtime Database (reglas: solo nodos autorizados)
                                                   │ (cuenta de servicio, solo Django lee)
App Flutter <──(HTTPS, JWT + RBAC)── Caddy ── Django/Gunicorn ── PostgreSQL (+ respaldo diario)
   └ SQLite local (Offline-First), alertas y notificaciones           └ mantenimiento diario
```

## 1. Lo que se necesita
- Un servidor Linux (VPS, 1 vCPU / 1 GB RAM alcanza) con Docker y Docker Compose.
- Un dominio (por ejemplo `api.moncodairy.cl`) con un registro DNS tipo A apuntando a la IP del servidor.
- Puertos 80 y 443 abiertos (Caddy los usa para el certificado HTTPS). Ningún otro puerto público.

## 2. Instalar
```bash
git clone https://github.com/degere/MoncoDairy.git && cd MoncoDairy && git checkout Entrega-Final
cd deploy
cp .env.produccion.example .env.produccion          # completar DOMINIO, SECRET_KEY, POSTGRES_PASSWORD...
cp /ruta/segura/serviceAccountKey.json secretos/    # cuenta de servicio de Firebase (proyecto moncopulli-bef38)
docker compose --env-file .env.produccion up -d --build
docker compose ps                                   # web debe quedar "healthy"
```
Caddy obtiene el certificado HTTPS solo. Verificar: `https://<dominio>/api/salud/` responde `{"status": "ok"}`.

## 3. Primer administrador y nodos
```bash
docker compose exec web python manage.py autorizar_correo admin@gmail.com --nombre "Administrador" --rol ADMINISTRADOR
docker compose exec web python manage.py configurar_firebase --node-id WEMOS-D1-01 --rotar-clave
```
El segundo comando imprime `NODE_EMAIL` y `NODE_PASSWORD` para el `secrets.h` del nodo, registra el nodo como
autorizado y despliega `database.rules.json`. Desde ahí, el administrador gestiona los usuarios en la app
(Ajustes → Usuarios y roles).

## 4. App apuntando al servidor
```bash
cd Flutter
flutter build apk --release --dart-define=API_BASE_URL=https://<dominio>
```
La versión release solo habla HTTPS (el tráfico sin cifrar se permite únicamente en builds de depuración).

## 5. Operación
- **Respaldos:** servicio `respaldo`, `pg_dump` diario en el volumen `respaldos` (14 días). Copiarlos fuera del
  servidor periódicamente. Restaurar: `docker compose exec -T db pg_restore -U moncodairy -d moncodairy --clean < archivo.dump`.
- **Mantenimiento:** servicio `mantenimiento`, cada 24 h borra telemetría de Firebase más antigua que
  `DIAS_RETENCION_TELEMETRIA` (plan Spark: 1 GB; ~85 MB por nodo con 60 días) y tokens/sesiones vencidos.
- **Registros:** volumen `registros` (`moncodairy.log`, rotativo): ingresos rechazados, cambios de usuarios, roles y corrales.
- **Monitoreo:** configurar un monitor externo gratuito (por ejemplo UptimeRobot) sobre `https://<dominio>/api/salud/`
  que avise por correo si el servidor cae. Los nodos caídos ya los avisa la app ("Nodo sin reportar").
- **Actualizar:** `git pull && docker compose --env-file .env.produccion up -d --build`.
