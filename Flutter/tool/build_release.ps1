<#
  Compila la app MoncoDairy Sense en modo release con las comprobaciones necesarias.

  Uso (desde la carpeta Flutter):
    .\tool\build_release.ps1 -ApiBaseUrl https://api.midominio.cl            # APK
    .\tool\build_release.ps1 -ApiBaseUrl https://api.midominio.cl -Bundle    # AAB (Play Store)

  Comprueba antes de compilar:
    1. La URL del servidor existe y es HTTPS (la release no acepta HTTP).
    2. Existe la llave de publicacion (android\key.properties y el .jks). Sin ella la app se firma con la
       llave de depuracion y el ingreso con Google falla, porque Firebase solo conoce la llave de publicacion.
       -PermitirLlaveDebug compila igual (solo para pruebas internas).
    3. Existe android\app\google-services.json (necesario para el ingreso con Google).
#>
param(
  [Parameter(Mandatory = $true)][string]$ApiBaseUrl,
  [switch]$Bundle,
  [switch]$PermitirLlaveDebug
)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

if ($ApiBaseUrl -notmatch '^https://[^/\s]+') {
  throw "API_BASE_URL debe empezar con https:// (recibido: $ApiBaseUrl). La version release no permite HTTP."
}
$ApiBaseUrl = $ApiBaseUrl.TrimEnd('/')

if (-not (Test-Path 'android\app\google-services.json')) {
  throw "Falta android\app\google-services.json (descargalo de la consola de Firebase, proyecto moncopulli-bef38)."
}

$llaveOk = $false
if (Test-Path 'android\key.properties') {
  $props = @{}
  Get-Content 'android\key.properties' | ForEach-Object {
    if ($_ -match '^\s*([^#=\s]+)\s*=\s*(.*)$') { $props[$Matches[1]] = $Matches[2].Trim() }
  }
  if ($props.ContainsKey('storeFile')) {
    $jks = $props['storeFile']
    if (-not [IO.Path]::IsPathRooted($jks)) { $jks = Join-Path 'android\app' $jks }
    $llaveOk = Test-Path $jks
  }
}
if (-not $llaveOk) {
  if (-not $PermitirLlaveDebug) {
    throw ("No se encontro la llave de publicacion (android\key.properties + .jks). " +
           "Restaurala desde tu respaldo seguro. Para una prueba interna usa -PermitirLlaveDebug " +
           "(el ingreso con Google no funcionara con esa firma).")
  }
  Write-Warning "Compilando con la llave de DEPURACION: no sirve para publicar y el ingreso con Google fallara."
}

$tipo = if ($Bundle) { 'appbundle' } else { 'apk' }
Write-Host "Compilando $tipo release contra $ApiBaseUrl ..."
flutter build $tipo --release "--dart-define=API_BASE_URL=$ApiBaseUrl"
if ($LASTEXITCODE -ne 0) { throw "flutter build fallo (codigo $LASTEXITCODE)." }

$salida = if ($Bundle) { 'build\app\outputs\bundle\release\app-release.aab' } else { 'build\app\outputs\flutter-apk\app-release.apk' }
Write-Host "Listo: $(Resolve-Path $salida)"
