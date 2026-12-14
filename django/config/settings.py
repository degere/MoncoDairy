"""
Django settings for config project (MoncoDairy API).
Configurado con conexión segura a Firebase Realtime Database & Cloud Firestore
y controles de seguridad actuales (JWT, RBAC, Throttling, CORS y Cabeceras HTTP).
"""

from pathlib import Path
import environ
import json
import logging
import os
import sys
from datetime import timedelta
import firebase_admin
from django.core.exceptions import ImproperlyConfigured
from firebase_admin import credentials

logger = logging.getLogger(__name__)

# Build paths inside the project like this: BASE_DIR / 'subdir'.
BASE_DIR = Path(__file__).resolve().parent.parent
RUNNING_TESTS = 'test' in sys.argv

env = environ.Env(
    DEBUG=(bool, False),
    CORS_ALLOW_ALL_ORIGINS=(bool, False),
)

env_file = os.path.join(BASE_DIR, '.env')
if os.path.exists(env_file):
    environ.Env.read_env(env_file)

# SECURITY WARNING: keep the secret key used in production secret!
SECRET_KEY = env(
    'SECRET_KEY',
    default='django-insecure-moncodairy-dev-secret-key-2026-segura-50chars-min',
)

# SECURITY WARNING: don't run with debug turned on in production!
DEBUG = env('DEBUG', default=False)

# En producción la clave debe venir del entorno (.env o variables del servidor), nunca la de ejemplo.
if not DEBUG and not RUNNING_TESTS and SECRET_KEY.startswith('django-insecure') and not env.bool('PERMITIR_CLAVE_DEMO', default=False):
    raise ImproperlyConfigured('Define SECRET_KEY en el entorno: la clave por defecto es solo para desarrollo.')

# 10.0.2.2 = el PC visto desde el emulador de Android. Para el celular real agrega la IP del PC en .env.
ALLOWED_HOSTS = env.list('ALLOWED_HOSTS', default=['localhost', '127.0.0.1', '10.0.2.2'])


# Application definition

INSTALLED_APPS = [
    'django.contrib.admin',
    'django.contrib.auth',
    'django.contrib.contenttypes',
    'django.contrib.sessions',
    'django.contrib.messages',
    'django.contrib.staticfiles',
    'sensores.apps.SensoresConfig',
    'rest_framework',
    'rest_framework_simplejwt',
    'rest_framework_simplejwt.token_blacklist',  # invalida tokens de renovación usados o de sesiones cerradas
    'corsheaders',
    'django_filters',
    'drf_spectacular',
    'django_extensions',
]

MIDDLEWARE = [
    'corsheaders.middleware.CorsMiddleware',
    'django.middleware.security.SecurityMiddleware',
    'whitenoise.middleware.WhiteNoiseMiddleware',  # archivos estáticos sin servidor aparte
    'django.contrib.sessions.middleware.SessionMiddleware',
    'django.middleware.common.CommonMiddleware',
    'django.middleware.csrf.CsrfViewMiddleware',
    'django.contrib.auth.middleware.AuthenticationMiddleware',
    'django.contrib.messages.middleware.MessageMiddleware',
    'django.middleware.clickjacking.XFrameOptionsMiddleware',
]

ROOT_URLCONF = 'config.urls'

TEMPLATES = [
    {
        'BACKEND': 'django.template.backends.django.DjangoTemplates',
        'DIRS': [BASE_DIR / 'templates'],
        'APP_DIRS': True,
        'OPTIONS': {
            'context_processors': [
                'django.template.context_processors.debug',
                'django.template.context_processors.request',
                'django.contrib.auth.context_processors.auth',
                'django.contrib.messages.context_processors.messages',
            ],
        },
    },
]

WSGI_APPLICATION = 'config.wsgi.application'


# Database
# Soporta PostgreSQL (DATABASE_URL en .env) y SQLite como respaldo local seguro
if RUNNING_TESTS:
    DATABASES = {
        'default': {
            'ENGINE': 'django.db.backends.sqlite3',
            'NAME': ':memory:',
        }
    }
    PASSWORD_HASHERS = [
        'django.contrib.auth.hashers.MD5PasswordHasher',
    ]
else:
    DATABASES = {
        'default': env.db('DATABASE_URL', default=f"sqlite:///{BASE_DIR / 'db.sqlite3'}")
    }


# Password validation
AUTH_PASSWORD_VALIDATORS = [
    {
        'NAME': 'django.contrib.auth.password_validation.UserAttributeSimilarityValidator',
    },
    {
        'NAME': 'django.contrib.auth.password_validation.MinimumLengthValidator',
    },
    {
        'NAME': 'django.contrib.auth.password_validation.CommonPasswordValidator',
    },
    {
        'NAME': 'django.contrib.auth.password_validation.NumericPasswordValidator',
    },
]


# Internationalization
LANGUAGE_CODE = 'es-cl'
TIME_ZONE = 'America/Santiago'
USE_I18N = True
USE_TZ = True


# Static files (CSS, JavaScript, Images)
STATIC_URL = 'static/'
STATIC_ROOT = os.path.join(BASE_DIR, 'staticfiles')
STORAGES = {
    'default': {'BACKEND': 'django.core.files.storage.FileSystemStorage'},
    'staticfiles': {'BACKEND': (
        'django.contrib.staticfiles.storage.StaticFilesStorage' if (DEBUG or RUNNING_TESTS)
        else 'whitenoise.storage.CompressedManifestStaticFilesStorage'
    )},
}
DEFAULT_AUTO_FIELD = 'django.db.models.BigAutoField'


# Django REST Framework - Seguridad, Autenticación JWT y Throttling (Rate Limiting)
REST_FRAMEWORK = {
    'DEFAULT_AUTHENTICATION_CLASSES': (
        'sensores.authentication.UsuarioPINJWTAuthentication',
        'rest_framework_simplejwt.authentication.JWTAuthentication',
        'rest_framework.authentication.SessionAuthentication',
    ),
    'DEFAULT_PERMISSION_CLASSES': (
        'rest_framework.permissions.IsAuthenticated',
    ),
    'DEFAULT_SCHEMA_CLASS': 'drf_spectacular.openapi.AutoSchema',
    'DEFAULT_FILTER_BACKENDS': (
        'django_filters.rest_framework.DjangoFilterBackend',
    ),
    'DEFAULT_THROTTLE_CLASSES': (
        'rest_framework.throttling.AnonRateThrottle',
        'rest_framework.throttling.UserRateThrottle',
        'rest_framework.throttling.ScopedRateThrottle',
    ),
    'DEFAULT_THROTTLE_RATES': {
        'anon': env('THROTTLE_ANON', default='60/min'),
        'user': env('THROTTLE_USER', default='300/min'),
        'login_pin': env('THROTTLE_LOGIN_PIN', default='5/min'),
        'iot_ingesta': env('THROTTLE_IOT_INGESTA', default='120/min'),
    },
}

SIMPLE_JWT = {
    'ACCESS_TOKEN_LIFETIME': timedelta(hours=12),
    # Sesión del teléfono: cada renovación entrega un refresh nuevo con el plazo completo,
    # así que solo vence tras JWT_REFRESH_DIAS días SIN abrir la app (180 por defecto).
    # Desactivar al usuario en Django la corta de inmediato (el refresh revisa que siga activo).
    'REFRESH_TOKEN_LIFETIME': timedelta(days=env.int('JWT_REFRESH_DIAS', default=180)),
    'ROTATE_REFRESH_TOKENS': True,
    'BLACKLIST_AFTER_ROTATION': True,
    'AUTH_HEADER_TYPES': ('Bearer',),
    'SIGNING_KEY': SECRET_KEY,
}

SPECTACULAR_SETTINGS = {
    'TITLE': 'MoncoDairy API',
    'DESCRIPTION': 'API REST para MoncoDairy conectada a Firebase Realtime Database y Cloud Firestore con controles de seguridad RBAC y JWT.',
    'VERSION': '1.1.0',
    'SERVE_INCLUDE_SCHEMA': False,
    # La documentación de la API (/api/docs, /api/schema) solo para administradores y veterinarios.
    'SERVE_PERMISSIONS': ['rest_framework.permissions.IsAdminUser'],
}


# Configuración segura de CORS
CORS_ALLOW_ALL_ORIGINS = env.bool('CORS_ALLOW_ALL_ORIGINS', default=False)
CORS_ALLOWED_ORIGINS = env.list(
    'CORS_ALLOWED_ORIGINS',
    default=['http://localhost:3000', 'http://127.0.0.1:8000']
)


# Normas de seguridad HTTP actuales (OWASP / Django Security)
SECURE_CONTENT_TYPE_NOSNIFF = True
X_FRAME_OPTIONS = 'DENY'
SESSION_COOKIE_HTTPONLY = True
CSRF_COOKIE_HTTPONLY = True
SESSION_COOKIE_SAMESITE = 'Lax'
CSRF_COOKIE_SAMESITE = 'Lax'

if not DEBUG and not RUNNING_TESTS:
    # Producción: todo por HTTPS. Para la demo local por HTTP poner SECURE_SSL_REDIRECT=False en .env.
    SECURE_SSL_REDIRECT = env.bool('SECURE_SSL_REDIRECT', default=True)
    # Detrás de un proxy con HTTPS (Caddy/nginx), que avisa el protocolo original en esta cabecera.
    if env.bool('DETRAS_DE_PROXY_HTTPS', default=False):
        SECURE_PROXY_SSL_HEADER = ('HTTP_X_FORWARDED_PROTO', 'https')
    SESSION_COOKIE_SECURE = True
    CSRF_COOKIE_SECURE = True
    SECURE_HSTS_SECONDS = 31536000
    SECURE_HSTS_INCLUDE_SUBDOMAINS = True
    SECURE_HSTS_PRELOAD = True


CSRF_TRUSTED_ORIGINS = env.list('CSRF_TRUSTED_ORIGINS', default=[])


# Configuración e Inicialización de Firebase (Proyecto: moncopulli-bef38)
# Clave del dispositivo IoT (cabecera X-API-Key en /api/iot/ingesta/). Vacia = solo usuarios autorizados.
IOT_API_KEY = env('IOT_API_KEY', default='')

FIREBASE_PROJECT_ID = env('FIREBASE_PROJECT_ID', default='moncopulli-bef38')
FIREBASE_DATABASE_URL = env(
    'FIREBASE_DATABASE_URL',
    default='https://moncopulli-bef38-default-rtdb.firebaseio.com'
)
FIREBASE_CREDENTIALS = env(
    'FIREBASE_CREDENTIALS_PATH',
    default=str(BASE_DIR / 'serviceAccountKey.json')
)
FIREBASE_CREDENTIALS_JSON = env('FIREBASE_CREDENTIALS_JSON', default='')

FIREBASE_OPTIONS = {
    'projectId': FIREBASE_PROJECT_ID,
    'databaseURL': FIREBASE_DATABASE_URL,
}

if not firebase_admin._apps:
    try:
        if os.path.exists(FIREBASE_CREDENTIALS):
            cred = credentials.Certificate(FIREBASE_CREDENTIALS)
            firebase_admin.initialize_app(cred, FIREBASE_OPTIONS)
        elif FIREBASE_CREDENTIALS_JSON:
            cred_dict = json.loads(FIREBASE_CREDENTIALS_JSON)
            cred = credentials.Certificate(cred_dict)
            firebase_admin.initialize_app(cred, FIREBASE_OPTIONS)
        elif os.environ.get('GOOGLE_APPLICATION_CREDENTIALS'):
            cred = credentials.ApplicationDefault()
            firebase_admin.initialize_app(cred, FIREBASE_OPTIONS)
    except Exception as exc:
        logger.warning("No se pudo inicializar firebase_admin con certificado directo: %s", exc)


# RBAC: corrales de maternidad (solo roles con permiso ver_maternidad reciben sus lecturas)
CORRALES_MATERNIDAD = env.list('CORRALES_MATERNIDAD', cast=int, default=[3])

# Caché (la usa el límite de intentos de login). Con varios procesos de servidor debe ser
# compartida: en producción CACHE_BACKEND=django.core.cache.backends.db.DatabaseCache
# (y `python manage.py createcachetable`).
CACHES = {
    'default': {
        'BACKEND': env('CACHE_BACKEND', default='django.core.cache.backends.locmem.LocMemCache'),
        'LOCATION': env('CACHE_LOCATION', default='moncodairy_cache'),
    }
}

# Registro de actividad: consola + archivo rotativo (auditoría de ingresos, usuarios y roles).
LOG_DIR = Path(env('LOG_DIR', default=str(BASE_DIR / 'logs')))
if not RUNNING_TESTS:
    LOG_DIR.mkdir(parents=True, exist_ok=True)
LOGGING = {
    'version': 1,
    'disable_existing_loggers': False,
    'formatters': {
        'simple': {'format': '%(asctime)s %(levelname)s %(name)s: %(message)s'},
    },
    'handlers': {
        'console': {'class': 'logging.StreamHandler', 'formatter': 'simple'},
        **({} if RUNNING_TESTS else {
            'archivo': {
                'class': 'logging.handlers.RotatingFileHandler',
                'filename': str(LOG_DIR / 'moncodairy.log'),
                'maxBytes': 5 * 1024 * 1024,
                'backupCount': 10,
                'encoding': 'utf-8',
                'formatter': 'simple',
            },
        }),
    },
    'loggers': {
        'sensores': {
            'handlers': ['console'] + ([] if RUNNING_TESTS else ['archivo']),
            'level': env('LOG_LEVEL', default='INFO'),
            'propagate': False,
        },
        'django.security': {
            'handlers': ['console'] + ([] if RUNNING_TESTS else ['archivo']),
            'level': 'WARNING',
            'propagate': False,
        },
    },
}

# Retención de telemetría en Firebase (plan Spark: 1 GB). Ver `manage.py purgar_telemetria`.
DIAS_RETENCION_TELEMETRIA = env.int('DIAS_RETENCION_TELEMETRIA', default=60)
