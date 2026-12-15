# MoncoDairy
Sistema para Proyecto Integrado.

## Entrega final: seguridad y despliegue
- **Despliegue en producción:** ver `deploy/README.md` (Docker Compose con PostgreSQL, respaldos diarios, Gunicorn y HTTPS automático con Caddy).
- **Nodo del sensor:** `nodo/CuidadodeTerneros/` (sensores modulares, buffer offline, cuenta propia en Firebase, OTA).
- **Seguridad de Firebase:** `python manage.py configurar_firebase` crea la cuenta de cada nodo y despliega `database.rules.json`.
- **App:** `Flutter/README.md` (configuración, Google + PIN, versión release firmada).

