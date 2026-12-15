# Imagen de producción del backend MoncoDairy (Django + Gunicorn).
FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app

COPY requirements.txt .
RUN pip install -r requirements.txt

COPY . .
RUN chmod +x /app/entrypoint.sh \
    && useradd --create-home --uid 1000 moncodairy \
    && mkdir -p /app/staticfiles /app/logs \
    && chown -R moncodairy:moncodairy /app

# Nunca como root dentro del contenedor.
USER moncodairy

EXPOSE 8000
ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["gunicorn", "config.wsgi:application", "--bind", "0.0.0.0:8000", "--workers", "3", "--timeout", "60", "--access-logfile", "-"]
