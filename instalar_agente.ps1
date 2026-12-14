#Requires -Version 5.1
<#
.SYNOPSIS
    Instalador autonomo del "Agente de Juegos IA" 100% offline (Ollama + Aider) para Windows 10/11.

.DESCRIPTION
    - Detecta la RAM y ofrece dos perfiles (8 GB solo CPU / 16 GB).
    - Configura OLLAMA_KV_CACHE_TYPE, OLLAMA_FLASH_ATTENTION y OLLAMA_MAX_LOADED_MODELS a nivel usuario.
    - Instala Ollama (winget o instalador oficial) y espera a que la API responda.
    - Descarga el modelo con cadena de fallback y crea el modelo custom "coder-html" (contexto 16K).
    - Crea la carpeta de trabajo con .aider.conf.yml, REGLAS_JUEGO.md, index.html e INICIAR_AGENTE.bat.
    - Instala Aider en un entorno virtual (.venv) dentro de la carpeta de trabajo.

.PARAMETER Perfil
    1 = Perfil 8 GB RAM (solo CPU). 2 = Perfil 16 GB RAM. Si se omite, se pregunta.

.PARAMETER Destino
    Carpeta de trabajo. Por defecto %USERPROFILE%\AgenteJuegos (se ofrece tambien el Escritorio).

.PARAMETER NoInteractivo
    No hace preguntas: usa el perfil sugerido segun la RAM y la carpeta por defecto.

.PARAMETER Modelo
    Modelo de Ollama a probar primero (por ejemplo qwen3.5:4b). Si falla, sigue la cadena del perfil.

.EXAMPLE
    irm https://raw.githubusercontent.com/DrawWare/agente-juegos-ollama/main/instalar_agente.ps1 | iex

.EXAMPLE
    & ([scriptblock]::Create((irm https://raw.githubusercontent.com/DrawWare/agente-juegos-ollama/main/instalar_agente.ps1))) -Perfil 1 -NoInteractivo

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\instalar_agente.ps1 -Perfil 1 -Modelo qwen3.5:4b
#>
# Este archivo debe quedar en ASCII puro y SIN BOM: "irm | iex" falla si el texto empieza con BOM,
# y PowerShell 5.1 lee como ANSI los .ps1 UTF-8 sin BOM (los acentos se romperian con -File).
[CmdletBinding()]
param(
    # Sin [ValidateSet]: bajo "irm | iex" el parametro llega vacio y el atributo hace fallar todo el script.
    [string]$Perfil,
    [string]$Destino,
    [switch]$NoInteractivo,
    [string]$Modelo
)

# Ejecutado con "irm | iex" o scriptblock no hay ruta de script: en ese caso no se usa "exit",
# porque cerraria la ventana de PowerShell del usuario.
$script:ViaIex   = -not $PSCommandPath
$script:Abortado = $false

# Los errores se manejan de forma explicita en cada paso (exit codes + try/catch).
$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

# =====================================================================
#  Constantes
# =====================================================================
$script:OllamaUrl    = 'http://127.0.0.1:11434'
$script:ModeloCustom = 'coder-html'
$script:OllamaExe    = $null
$script:TotalPasos   = 8
$script:LogFile      = Join-Path $env:TEMP ('instalar_agente_{0:yyyyMMdd_HHmmss}.log' -f (Get-Date))

$script:Perfiles = @{
    '1' = @{
        Nombre  = 'Perfil 8 GB RAM (Solo CPU - Recomendado para bajos recursos)'
        # qwen2.5-coder:3b primero: responde directo (sin bloque <think>), lo mas agil en CPU con 8 GB.
        # qwen3.5:4b razona antes de escribir codigo: mejor calidad, pero mucho mas lento sin GPU (-Modelo qwen3.5:4b).
        Modelos = @('qwen2.5-coder:3b', 'qwen3.5:4b', 'phi4-mini:3.8b')
    }
    '2' = @{
        Nombre  = 'Perfil 16 GB RAM (CPU potente / Core i7)'
        # Los ultimos tres son ultimo recurso (cadena del perfil 8 GB) por si fallan los dos principales.
        Modelos = @('qwen2.5-coder:7b', 'qwen3.5:9b', 'qwen2.5-coder:3b', 'qwen3.5:4b', 'phi4-mini:3.8b')
    }
}

$script:VariablesOllama = [ordered]@{
    OLLAMA_KV_CACHE_TYPE     = 'q8_0'
    OLLAMA_FLASH_ATTENTION   = '1'
    OLLAMA_MAX_LOADED_MODELS = '1'
}

# =====================================================================
#  Salida en consola y log
# =====================================================================
function Write-LogFile {
    param([string]$Nivel, [string]$Mensaje)
    try {
        Add-Content -LiteralPath $script:LogFile -Value ('{0:HH:mm:ss} [{1}] {2}' -f (Get-Date), $Nivel, $Mensaje) -Encoding UTF8
    } catch { }
}

function Write-Ok {
    param([string]$Mensaje)
    Write-Host '[OK]    ' -ForegroundColor Green -NoNewline
    Write-Host $Mensaje
    Write-LogFile 'OK' $Mensaje
}

function Write-Info {
    param([string]$Mensaje)
    Write-Host '[INFO]  ' -ForegroundColor Cyan -NoNewline
    Write-Host $Mensaje
    Write-LogFile 'INFO' $Mensaje
}

function Write-Warn {
    param([string]$Mensaje)
    Write-Host '[AVISO] ' -ForegroundColor Yellow -NoNewline
    Write-Host $Mensaje
    Write-LogFile 'AVISO' $Mensaje
}

function Write-Err {
    param([string]$Mensaje)
    Write-Host '[ERROR] ' -ForegroundColor Red -NoNewline
    Write-Host $Mensaje
    Write-LogFile 'ERROR' $Mensaje
}

function Write-Paso {
    param([int]$Numero, [string]$Titulo)
    Write-Host ''
    Write-Host ('==== [{0}/{1}] {2} ' -f $Numero, $script:TotalPasos, $Titulo).PadRight(70, '=') -ForegroundColor Magenta
    Write-LogFile 'PASO' ('{0}/{1} {2}' -f $Numero, $script:TotalPasos, $Titulo)
}

function Wait-Tecla {
    if (-not $NoInteractivo) {
        Write-Host ''
        if ($script:ViaIex) { $txt = 'Presiona ENTER para terminar' } else { $txt = 'Presiona ENTER para cerrar' }
        [void](Read-Host $txt)
    }
}

function Stop-Instalacion {
    param([string]$Mensaje)
    Write-Err $Mensaje
    Write-Info "Detalle completo en el log: $script:LogFile"
    Wait-Tecla
    if ($script:ViaIex) {
        # Corta la instalacion sin cerrar la consola; el bloque principal lo atrapa en silencio.
        $script:Abortado = $true
        throw 'Instalacion abortada.'
    }
    exit 1
}

function Show-Banner {
    Write-Host ''
    Write-Host '  ==============================================================' -ForegroundColor Cyan
    Write-Host '     AGENTE DE JUEGOS IA - 100% OFFLINE (Ollama + Aider)'          -ForegroundColor Cyan
    Write-Host '     Instalador para Windows 10/11 - PCs de 8 GB / 16 GB sin GPU'   -ForegroundColor Cyan
    Write-Host '  ==============================================================' -ForegroundColor Cyan
    Write-Host ''
    Write-Info "Log de la instalacion: $script:LogFile"
}

# =====================================================================
#  Utilidades generales
# =====================================================================
function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user    = [Environment]::GetEnvironmentVariable('Path', 'User')
    $extra   = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Ollama'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps'),
        (Join-Path $env:USERPROFILE '.local\bin')
    )
    $partes = @($env:Path -split ';') + @($machine -split ';') + @($user -split ';') + $extra |
        Where-Object { $_ -and $_.Trim() } |
        Select-Object -Unique
    $env:Path = ($partes -join ';')
}

function Invoke-Nativo {
    <#
        Ejecuta un programa externo mostrando su salida directamente en la consola
        (barras de progreso incluidas) y devuelve SOLO su codigo de salida.
    #>
    param([string]$Exe, [string[]]$Argumentos = @())
    $argStr = ($Argumentos | ForEach-Object {
            if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
        }) -join ' '
    Write-LogFile 'CMD' ("{0} {1}" -f $Exe, $argStr)
    try {
        $sp = @{ FilePath = $Exe; NoNewWindow = $true; PassThru = $true; ErrorAction = 'Stop' }
        if ($argStr) { $sp.ArgumentList = $argStr }
        $p = Start-Process @sp
        $null = $p.Handle   # necesario para que ExitCode quede disponible en PS 5.1
        $p.WaitForExit()
        Write-LogFile 'CMD' ("exit={0}" -f $p.ExitCode)
        return [int]$p.ExitCode
    } catch {
        Write-LogFile 'ERROR' ("No se pudo ejecutar {0}: {1}" -f $Exe, $_.Exception.Message)
        return 9999
    }
}

function Save-Archivo {
    param([string]$Url, [string]$Ruta)
    Write-LogFile 'INFO' "Descargando $Url -> $Ruta"
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($curl) {
        $code = Invoke-Nativo $curl.Source @('-L', '--fail', '--retry', '3', '-o', $Ruta, $Url)
        if ($code -eq 0 -and (Test-Path -LiteralPath $Ruta)) { return $true }
    }
    try {
        Invoke-WebRequest -Uri $Url -OutFile $Ruta -UseBasicParsing -ErrorAction Stop
        return (Test-Path -LiteralPath $Ruta)
    } catch {
        Write-LogFile 'ERROR' $_.Exception.Message
        return $false
    }
}

function Write-ArchivoTexto {
    <# Escribe UTF-8 sin BOM. Hace respaldo .bak si el archivo existia con otro contenido. #>
    param([string]$Ruta, [string]$Contenido, [switch]$Crlf)
    $texto = $Contenido -replace "`r`n", "`n"
    if (-not $texto.EndsWith("`n")) { $texto += "`n" }
    if ($Crlf) { $texto = $texto -replace "`n", "`r`n" }
    if (Test-Path -LiteralPath $Ruta) {
        $actual = [System.IO.File]::ReadAllText($Ruta)
        if ($actual -ne $texto) {
            Copy-Item -LiteralPath $Ruta -Destination "$Ruta.bak" -Force
            Write-Info ("Respaldo del archivo anterior: {0}.bak" -f (Split-Path $Ruta -Leaf))
        }
    }
    [System.IO.File]::WriteAllText($Ruta, $texto, (New-Object System.Text.UTF8Encoding($false)))
}

function Test-EsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

# =====================================================================
#  Paso 1: hardware, perfil y carpeta
# =====================================================================
function Get-RamGB {
    try {
        $bytes = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory
    } catch {
        try { $bytes = (Get-WmiObject -Class Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory } catch { $bytes = 0 }
    }
    return [math]::Round(($bytes / 1GB), 1)
}

function Select-Perfil {
    param([double]$RamGB)
    if ($RamGB -ge 15) { $sugerido = '2' } else { $sugerido = '1' }

    Write-Host ''
    if ($RamGB -gt 0) {
        Write-Host ('  RAM total detectada: {0} GB' -f $RamGB) -ForegroundColor White
    } else {
        Write-Warn 'No se pudo detectar la RAM; elegi el perfil manualmente.'
    }
    Write-Host ''
    Write-Host '  [1] Perfil 8 GB RAM (Solo CPU - Recomendado para bajos recursos)' -ForegroundColor White
    Write-Host '      qwen2.5-coder:3b (rapido, sin "pensar")  ->  fallback: qwen3.5:4b  ->  phi4-mini:3.8b' -ForegroundColor DarkGray
    Write-Host '  [2] Perfil 16 GB RAM (CPU potente / Core i7)' -ForegroundColor White
    Write-Host '      qwen2.5-coder:7b  ->  fallback: qwen3.5:9b' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host ('  Sugerido para este equipo: [{0}]' -f $sugerido) -ForegroundColor Cyan

    if ($Perfil) {
        $sel = $Perfil.Trim()
        if ($sel -notin @('1', '2')) { Stop-Instalacion "-Perfil debe ser 1 o 2 (recibido: '$Perfil')." }
        Write-Info "Perfil recibido por parametro: [$sel]"
    } elseif ($NoInteractivo) {
        $sel = $sugerido
        Write-Info "Modo no interactivo: se usa el perfil sugerido [$sel]"
    } else {
        do {
            $r = Read-Host ("  Elegi una opcion [1/2] (ENTER = {0})" -f $sugerido)
            if ([string]::IsNullOrWhiteSpace($r)) { $r = $sugerido }
            $r = $r.Trim()
            if ($r -notin @('1', '2')) { Write-Warn 'Opcion invalida. Escribi 1 o 2.' }
        } while ($r -notin @('1', '2'))
        $sel = $r

        if ($sel -eq '2' -and $RamGB -gt 0 -and $RamGB -lt 14) {
            Write-Warn ('Elegiste el perfil de 16 GB pero el equipo tiene {0} GB: puede quedarse sin memoria o ir muy lento.' -f $RamGB)
            $c = Read-Host '  Continuar igual con el perfil 2? [s/N]'
            if ($c -notmatch '^[sSyY]') { $sel = '1'; Write-Info 'Se usa el perfil 1 (8 GB).' }
        }
    }
    Write-Ok ("Perfil elegido: [{0}] {1}" -f $sel, $script:Perfiles[$sel].Nombre)
    return $sel
}

function Select-Destino {
    $porDefecto = Join-Path $env:USERPROFILE 'AgenteJuegos'
    if ($Destino) { return [System.IO.Path]::GetFullPath($Destino) }
    if ($NoInteractivo) { return $porDefecto }

    $escritorio = [Environment]::GetFolderPath('Desktop')
    if (-not $escritorio) { $escritorio = Join-Path $env:USERPROFILE 'Desktop' }
    $enEscritorio = Join-Path $escritorio 'AgenteJuegos'

    Write-Host ''
    Write-Host '  Donde queres crear la carpeta de trabajo?' -ForegroundColor White
    Write-Host "  [1] $porDefecto  (por defecto)"
    Write-Host "  [2] $enEscritorio"
    Write-Host '  [3] Otra ruta'
    do {
        $r = Read-Host '  Opcion [1/2/3] (ENTER = 1)'
        if ([string]::IsNullOrWhiteSpace($r)) { $r = '1' }
        $r = $r.Trim()
    } while ($r -notin @('1', '2', '3'))

    switch ($r) {
        '1' { return $porDefecto }
        '2' { return $enEscritorio }
        '3' {
            do { $ruta = Read-Host '  Ruta completa' } while ([string]::IsNullOrWhiteSpace($ruta))
            return [System.IO.Path]::GetFullPath($ruta.Trim().Trim('"'))
        }
    }
}

function Test-EspacioDisco {
    try {
        $drive = (Get-Item -LiteralPath $env:USERPROFILE).PSDrive.Name
        $libreGB = [math]::Round(((Get-PSDrive -Name $drive -ErrorAction Stop).Free / 1GB), 1)
        if ($libreGB -lt 12) {
            Write-Warn ("Espacio libre en {0}: {1} GB. Se recomiendan al menos 12 GB (modelos + Aider)." -f $drive, $libreGB)
        } else {
            Write-Ok ("Espacio libre en {0}: {1} GB" -f $drive, $libreGB)
        }
    } catch {
        Write-Warn 'No se pudo comprobar el espacio en disco.'
    }
}

# =====================================================================
#  Paso 2: variables de entorno de Ollama
# =====================================================================
function Set-OllamaEnv {
    $esAdmin = Test-EsAdmin
    foreach ($k in $script:VariablesOllama.Keys) {
        $v = $script:VariablesOllama[$k]
        try {
            [Environment]::SetEnvironmentVariable($k, $v, 'User')
            if ($esAdmin) { [Environment]::SetEnvironmentVariable($k, $v, 'Machine') }
            Set-Item -Path ("Env:{0}" -f $k) -Value $v
            $leido = [Environment]::GetEnvironmentVariable($k, 'User')
            if ($leido -ne $v) { throw "valor leido '$leido' distinto de '$v'" }
            Write-Ok ("{0}={1}" -f $k, $v)
        } catch {
            Stop-Instalacion ("No se pudo configurar {0}: {1}" -f $k, $_.Exception.Message)
        }
    }
    if ($esAdmin) {
        Write-Info 'Variables guardadas a nivel usuario y sistema (sesion de administrador).'
    } else {
        Write-Info 'Variables guardadas a nivel usuario (permanentes).'
    }
}

# =====================================================================
#  Paso 3 y 4: Ollama
# =====================================================================
function Find-Ollama {
    $c = Get-Command ollama.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    foreach ($p in @(
            (Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'),
            (Join-Path $env:ProgramFiles 'Ollama\ollama.exe'))) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Install-Ollama {
    $exe = Find-Ollama
    if ($exe) {
        $script:OllamaExe = $exe
        Write-Ok "Ollama ya esta instalado: $exe"
        return
    }

    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($winget) {
        Write-Info 'Instalando Ollama con winget (silencioso, puede tardar varios minutos)...'
        $code = Invoke-Nativo $winget.Source @('install', '--id', 'Ollama.Ollama', '-e', '--silent',
            '--accept-package-agreements', '--accept-source-agreements')
        Update-SessionPath
        $exe = Find-Ollama
        if (-not $exe) { Write-Warn "winget no pudo instalar Ollama (codigo $code)." }
    } else {
        Write-Warn 'winget no esta disponible en este equipo.'
    }

    if (-not $exe) {
        Write-Info 'Plan B: descargando el instalador oficial de Ollama...'
        $setup = Join-Path $env:TEMP 'OllamaSetup.exe'
        if (-not (Save-Archivo 'https://ollama.com/download/OllamaSetup.exe' $setup)) {
            Stop-Instalacion 'No se pudo descargar OllamaSetup.exe. Revisa la conexion a internet.'
        }
        Write-Info 'Ejecutando el instalador en modo silencioso...'
        $code = Invoke-Nativo $setup @('/VERYSILENT', '/NORESTART', '/SUPPRESSMSGBOXES', '/SP-')
        Remove-Item -LiteralPath $setup -Force -ErrorAction SilentlyContinue
        Update-SessionPath
        $exe = Find-Ollama
        if (-not $exe) { Stop-Instalacion "El instalador de Ollama termino con codigo $code y no se encontro ollama.exe." }
    }

    $script:OllamaExe = $exe
    Write-Ok "Ollama instalado: $exe"
}

function Test-OllamaApi {
    try {
        $null = Invoke-RestMethod -Uri "$script:OllamaUrl/api/version" -TimeoutSec 3 -UseBasicParsing -ErrorAction Stop
        return $true
    } catch { return $false }
}

function Wait-OllamaApi {
    param([int]$Segundos = 90)
    Write-Host '        Esperando a la API de Ollama ' -NoNewline
    for ($i = 0; $i -lt $Segundos; $i++) {
        if (Test-OllamaApi) { Write-Host ' listo'; return $true }
        Write-Host '.' -NoNewline
        Start-Sleep -Seconds 1
    }
    Write-Host ' sin respuesta'
    return $false
}

function Stop-OllamaProcesos {
    $procs = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'ollama*' }
    if ($procs) {
        Write-Info 'Deteniendo Ollama para que tome las variables nuevas...'
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 3
    }
}

function Start-OllamaServicio {
    # Reinicio siempre: si Ollama ya estaba corriendo, no tiene las variables nuevas.
    Stop-OllamaProcesos
    foreach ($k in $script:VariablesOllama.Keys) { Set-Item -Path ("Env:{0}" -f $k) -Value $script:VariablesOllama[$k] }
    Write-Info 'Iniciando "ollama serve" en segundo plano...'
    try {
        Start-Process -FilePath $script:OllamaExe -ArgumentList 'serve' -WindowStyle Hidden -ErrorAction Stop | Out-Null
    } catch {
        Stop-Instalacion ("No se pudo iniciar ollama serve: {0}" -f $_.Exception.Message)
    }
    if (-not (Wait-OllamaApi 90)) {
        Stop-Instalacion "Ollama no respondio en $script:OllamaUrl despues de 90 segundos."
    }
    try {
        $ver = (Invoke-RestMethod -Uri "$script:OllamaUrl/api/version" -TimeoutSec 5 -UseBasicParsing).version
        Write-Ok "Ollama $ver respondiendo en $script:OllamaUrl"
    } catch {
        Write-Ok "Ollama respondiendo en $script:OllamaUrl"
    }
}

# =====================================================================
#  Paso 5 y 6: modelos
# =====================================================================
function Test-ModeloLocal {
    param([string]$Modelo)
    & $script:OllamaExe show $Modelo *> $null
    return ($LASTEXITCODE -eq 0)
}

function Get-ModeloBase {
    param([string[]]$Cadena)
    Write-Info ("Cadena de modelos: {0}" -f ($Cadena -join '  ->  '))
    foreach ($m in $Cadena) {
        if (Test-ModeloLocal $m) {
            Write-Ok "El modelo $m ya esta descargado."
            return $m
        }
        for ($intento = 1; $intento -le 2; $intento++) {
            Write-Info "Descargando $m (intento $intento/2). Puede tardar bastante segun tu conexion..."
            $code = Invoke-Nativo $script:OllamaExe @('pull', $m)
            if ($code -eq 0 -and (Test-ModeloLocal $m)) {
                Write-Ok "Modelo descargado: $m"
                return $m
            }
            Write-Warn "Fallo la descarga de $m (codigo $code)."
            if (-not (Test-OllamaApi)) {
                Write-Warn 'La API de Ollama dejo de responder; se reinicia el servicio.'
                Start-OllamaServicio
            }
            Start-Sleep -Seconds 3
        }
        Write-Warn "Se descarta $m y se prueba el siguiente modelo de la cadena."
    }
    return $null
}

function New-ModeloCustom {
    param([string]$Base)
    $tmpDir = Join-Path $env:TEMP ('agente_modelfile_{0}' -f ([guid]::NewGuid().ToString('N').Substring(0, 8)))
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
    $modelfile = Join-Path $tmpDir 'Modelfile'
    $contenido = "FROM $Base`nPARAMETER num_ctx 16384`nPARAMETER temperature 0.2`n"
    [System.IO.File]::WriteAllText($modelfile, $contenido, (New-Object System.Text.UTF8Encoding($false)))
    Write-Info "Modelfile temporal: FROM $Base / num_ctx 16384 / temperature 0.2"

    $code = Invoke-Nativo $script:OllamaExe @('create', $script:ModeloCustom, '-f', $modelfile)
    Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    if ($code -ne 0 -or -not (Test-ModeloLocal $script:ModeloCustom)) {
        Stop-Instalacion "No se pudo crear el modelo $script:ModeloCustom (codigo $code)."
    }
    Write-Ok "Modelo custom '$script:ModeloCustom' creado (contexto 16K). Modelfile temporal eliminado."
}

function Test-ModeloCustom {
    Write-Info 'Prueba rapida del modelo (lo carga en RAM una vez; puede tardar 1-3 minutos)...'
    $body = @{
        model      = $script:ModeloCustom
        prompt     = 'Responde solo con la palabra OK'
        stream     = $false
        keep_alive = 0
        options    = @{ num_predict = 16 }
    } | ConvertTo-Json -Depth 4
    try {
        $null = Invoke-RestMethod -Uri "$script:OllamaUrl/api/generate" -Method Post -Body $body `
            -ContentType 'application/json' -TimeoutSec 600 -UseBasicParsing -ErrorAction Stop
        Write-Ok 'El modelo carga y responde correctamente.'
    } catch {
        Write-Warn ("La prueba del modelo fallo: {0}" -f $_.Exception.Message)
        Write-Warn 'Puede ser falta de RAM libre. Cerra programas pesados antes de usar el agente.'
    }
}

# =====================================================================
#  Paso 7: carpeta de trabajo y archivos
# =====================================================================
function Get-ContenidoAiderConf {
    param([bool]$UsarGit)
    if ($UsarGit) { $git = 'true' } else { $git = 'false' }
    return @"
# Configuracion de Aider generada por instalar_agente.ps1
# Modelo local servido por Ollama (contexto de 16K definido en el Modelfile de coder-html)
model: ollama_chat/coder-html
weak-model: ollama_chat/coder-html
edit-format: diff
auto-commits: false
dirty-commits: false
map-tokens: 512

# Ajustes del modelo local (contexto fijo de 16K, sin costo por token)
model-settings-file: .aider.model.settings.yml
model-metadata-file: .aider.model.metadata.json
set-env:
  - OLLAMA_API_BASE=http://127.0.0.1:11434

# Experiencia 100% offline y sin preguntas innecesarias
git: $git
chat-language: Spanish
show-model-warnings: false
check-update: false
show-release-notes: false
analytics-disable: true
suggest-shell-commands: false
detect-urls: false
"@
}

function Get-ContenidoModelSettings {
    return @'
# Ajustes de Aider para el modelo local coder-html
- name: ollama_chat/coder-html
  edit_format: diff
  use_repo_map: true
  use_temperature: 0.2
  reasoning_tag: think
  extra_params:
    num_ctx: 16384
'@
}

function Get-ContenidoModelMetadata {
    return @'
{
  "ollama_chat/coder-html": {
    "max_tokens": 8192,
    "max_input_tokens": 16384,
    "max_output_tokens": 8192,
    "input_cost_per_token": 0,
    "output_cost_per_token": 0,
    "litellm_provider": "ollama_chat",
    "mode": "chat"
  }
}
'@
}

function Get-ContenidoReglas {
    return @'
# REGLAS OBLIGATORIAS PARA PROGRAMAR EL JUEGO

Sos un programador experto en videojuegos HTML5. Cumpli TODAS estas reglas en CADA respuesta.

## 1. Un unico archivo
- Todo el juego vive en `index.html`: HTML + CSS (`<style>`) + JavaScript (`<script>`) juntos.
- PROHIBIDO crear otros archivos (.js, .css, .json, imagenes, audio).
- PROHIBIDO usar librerias, frameworks, CDNs, `import`, `fetch`, fuentes web o cualquier recurso externo.
- El juego debe funcionar 100% offline abriendo `index.html` con doble clic.

## 2. Graficos
- Dibuja todo con la API Canvas 2D (`fillRect`, `arc`, `beginPath`, `lineTo`, gradientes, `save/restore`) o SVG inline.
- Sin imagenes externas ni base64: los sprites se dibujan con codigo (formas geometricas o matrices de pixeles).
- Usa una paleta de colores coherente definida como constantes en la seccion CONFIG.

## 3. Sonido
- Solo sonido procedural con la Web Audio API (`AudioContext`, `OscillatorNode`, `GainNode`, ruido con `AudioBuffer`).
- Crea o reanuda el `AudioContext` recien despues de la primera interaccion del usuario (tecla o clic).
- Sin archivos de audio de ningun tipo.

## 4. Construccion incremental en 4 fases
Trabaja SOLO en la fase que se te pida. No adelantes fases.
1. **Fase 1 - Base/Canvas:** estructura HTML, canvas, bucle `requestAnimationFrame` con delta time, estados del juego (titulo, jugando, pausa, game over) y dibujo del jugador.
2. **Fase 2 - Fisicas/Controles:** entrada de teclado (y mouse/tactil si aplica), movimiento con `dt`, colisiones (AABB o circulos), limites de pantalla.
3. **Fase 3 - Enemigos/Niveles/UI:** enemigos con comportamiento, progresion de niveles o dificultad, puntaje, vidas, HUD, record en `localStorage`.
4. **Fase 4 - Particulas/Sonido/Pulido:** sistema de particulas, efectos de sonido Web Audio, sacudida de camara, transiciones y ajustes finales.

Al terminar cada fase el juego debe abrir y funcionar sin errores en la consola del navegador.

## 5. Como editar (MUY IMPORTANTE)
- Edita SIEMPRE con bloques SEARCH/REPLACE pequenos y precisos (formato diff).
- El texto de SEARCH debe ser una copia EXACTA de lineas que existen hoy en `index.html` (mismos espacios e indentacion).
- NUNCA borres ni reescribas codigo existente que funciona, salvo que se pida explicitamente. Agrega codigo nuevo.
- NUNCA reemplaces el archivo completo, NUNCA uses `...` ni comentarios como `// resto del codigo igual`.
- Respeta las secciones marcadas `// ===== NOMBRE =====` (CONFIG, ESTADO, INPUT, UPDATE, RENDER, BUCLE PRINCIPAL).
  Podes crear secciones nuevas con el mismo formato (por ejemplo `// ===== ENEMIGOS =====`).
- Si un cambio es grande, dividilo en varios bloques SEARCH/REPLACE chicos.

## 6. Calidad del codigo
- JavaScript moderno (ES2020) con `'use strict'`, `const`/`let`, nada de `var`.
- Todo movimiento y temporizador usa `dt` (delta time en segundos). Un solo bucle `requestAnimationFrame`.
- El estado del juego vive en objetos/arrays dentro de la seccion ESTADO, no en variables sueltas.
- Funciones cortas y reutilizables, comentarios breves en espanol.
- Limite total aproximado: 1000 lineas. Codigo compacto, sin duplicacion.

## 7. Formato de las respuestas
- Responde en espanol.
- Antes de los bloques de edicion, explica en maximo 3 lineas que vas a cambiar.
- No pidas permiso ni hagas preguntas si la consigna es clara: implementa directamente.
'@
}

function Get-ContenidoIndex {
    return @'
<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Mi Juego</title>
<style>
  html, body { margin: 0; height: 100%; background: #111; }
  body { display: flex; align-items: center; justify-content: center; overflow: hidden; font-family: monospace; }
  canvas { background: #000; display: block; box-shadow: 0 0 32px rgba(0, 0, 0, 0.8); }
</style>
</head>
<body>
<canvas id="game" width="800" height="600"></canvas>
<script>
'use strict';

// ===== CONFIG =====
const canvas = document.getElementById('game');
const ctx = canvas.getContext('2d');
const W = canvas.width;
const H = canvas.height;

// ===== ESTADO =====
const state = {
  time: 0
};

// ===== INPUT =====
const keys = {};
window.addEventListener('keydown', (e) => { keys[e.code] = true; });
window.addEventListener('keyup', (e) => { keys[e.code] = false; });

// ===== UPDATE =====
function update(dt) {
  state.time += dt;
}

// ===== RENDER =====
function render() {
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, W, H);
  ctx.fillStyle = '#3f3';
  ctx.font = '20px monospace';
  ctx.textAlign = 'center';
  ctx.fillText('Plantilla lista: pedile un juego a Aider', W / 2, H / 2);
}

// ===== BUCLE PRINCIPAL =====
let last = performance.now();
function loop(now) {
  const dt = Math.min((now - last) / 1000, 0.05);
  last = now;
  update(dt);
  render();
  requestAnimationFrame(loop);
}
requestAnimationFrame(loop);
</script>
</body>
</html>
'@
}

function Get-ContenidoLanzador {
    # Solo ASCII: cmd.exe no se lleva bien con acentos en archivos .bat
    return @'
@echo off
setlocal EnableExtensions
chcp 65001 >nul
title Agente de Juegos IA - Aider + Ollama
cd /d "%~dp0"

rem ---- Variables de Ollama (por si el servidor se inicia desde aca) ----
set "OLLAMA_KV_CACHE_TYPE=q8_0"
set "OLLAMA_FLASH_ATTENTION=1"
set "OLLAMA_MAX_LOADED_MODELS=1"
set "OLLAMA_API_BASE=http://127.0.0.1:11434"
set "PYTHONUTF8=1"
set "PYTHONIOENCODING=utf-8"

echo.
echo  ==========================================
echo    AGENTE DE JUEGOS IA  (Aider + Ollama)
echo  ==========================================
echo.

rem ---- 1. Localizar ollama.exe ----
where ollama >nul 2>&1
if not errorlevel 1 goto ollama_ok
if exist "%LOCALAPPDATA%\Programs\Ollama\ollama.exe" (
  set "PATH=%LOCALAPPDATA%\Programs\Ollama;%PATH%"
  goto ollama_ok
)
if exist "%ProgramFiles%\Ollama\ollama.exe" (
  set "PATH=%ProgramFiles%\Ollama;%PATH%"
  goto ollama_ok
)
echo [ERROR] No se encontro Ollama. Ejecuta de nuevo instalar_agente.ps1
goto fin_error

:ollama_ok
rem ---- 2. Verificar o levantar el servidor ----
call :health
if not errorlevel 1 (
  echo [OK]    Ollama ya esta corriendo.
  goto servidor_ok
)
echo [INFO]  Iniciando "ollama serve" en segundo plano...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'ollama' -ArgumentList 'serve' -WindowStyle Hidden"
set /a intentos=0
:esperar
call :health
if not errorlevel 1 goto servidor_iniciado
set /a intentos+=1
if %intentos% GEQ 60 (
  echo [ERROR] Ollama no respondio en http://127.0.0.1:11434 tras 60 segundos.
  goto fin_error
)
timeout /t 1 /nobreak >nul
goto esperar

:servidor_iniciado
echo [OK]    Ollama iniciado.

:servidor_ok
rem ---- 3. Verificar el modelo custom ----
ollama show coder-html >nul 2>&1
if errorlevel 1 (
  echo [ERROR] No existe el modelo "coder-html". Ejecuta de nuevo instalar_agente.ps1
  goto fin_error
)
echo [OK]    Modelo coder-html disponible.

rem ---- 4. Activar el entorno virtual de Aider ----
if not exist ".venv\Scripts\activate.bat" (
  echo [ERROR] No se encontro el entorno virtual .venv. Ejecuta de nuevo instalar_agente.ps1
  goto fin_error
)
call ".venv\Scripts\activate.bat"
where aider >nul 2>&1
if errorlevel 1 (
  echo [ERROR] Aider no esta instalado en .venv. Ejecuta de nuevo instalar_agente.ps1
  goto fin_error
)

rem ---- 5. Lanzar Aider ----
echo [INFO]  Abriendo Aider. Escribi /exit para salir.
echo [INFO]  Abri index.html en el navegador para ver el juego. Recarga con F5 tras cada cambio.
echo.
aider --read REGLAS_JUEGO.md index.html %*
echo.
echo [INFO]  Aider se cerro.
pause
exit /b 0

:fin_error
echo.
pause
exit /b 1

:health
where curl >nul 2>&1
if errorlevel 1 goto health_ps
curl -s -o nul -m 2 http://127.0.0.1:11434/api/version
exit /b %errorlevel%
:health_ps
powershell -NoProfile -Command "try { $null = Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 -Uri 'http://127.0.0.1:11434/api/version'; exit 0 } catch { exit 1 }"
exit /b %errorlevel%
'@
}

function Get-ContenidoGitignore {
    return @'
.venv/
.aider*
!.aider.conf.yml
!.aider.model.settings.yml
!.aider.model.metadata.json
*.bak
'@
}

function Get-ContenidoPrompts {
    return @'
PROMPTS SUGERIDOS (copialos y pegalos dentro de Aider, de a uno, en orden)
==========================================================================

Tras cada respuesta: abri o recarga index.html en el navegador (F5) y proba el juego.
Si algo se rompio, pedile a Aider que lo arregle describiendo el error de la consola (F12).

--- FASE 1 ---
Fase 1 de REGLAS_JUEGO.md: converti index.html en la base de un juego arcade de naves llamado "Astro Defensa". Fondo de estrellas animado en varias capas, nave del jugador dibujada con Canvas en la parte inferior, pantalla de titulo con "Presiona ENTER para empezar" y estados del juego (titulo, jugando, pausa con P, game over). Solo la fase 1.

--- FASE 2 ---
Fase 2 de REGLAS_JUEGO.md: agrega controles con flechas/WASD con aceleracion y friccion usando dt, disparo con ESPACIO con tiempo de recarga, balas que se mueven hacia arriba y se eliminan al salir de pantalla, y limites de pantalla para la nave. No borres nada de la fase 1.

--- FASE 3 ---
Fase 3 de REGLAS_JUEGO.md: agrega oleadas de enemigos dibujados con Canvas que bajan en formacion y disparan, colisiones bala-enemigo y enemigo-jugador, 3 vidas, puntaje, nivel que sube cada oleada, HUD arriba y record guardado en localStorage. No borres nada anterior.

--- FASE 4 ---
Fase 4 de REGLAS_JUEGO.md: agrega explosiones con particulas, sacudida de pantalla al recibir dano, efectos de sonido procedurales con Web Audio API (disparo, explosion, game over) y una transicion suave entre estados. No borres nada anterior.
'@
}

function New-ArchivosProyecto {
    param([string]$Dir)
    try {
        New-Item -ItemType Directory -Path $Dir -Force -ErrorAction Stop | Out-Null
    } catch {
        Stop-Instalacion ("No se pudo crear la carpeta {0}: {1}" -f $Dir, $_.Exception.Message)
    }
    Write-Ok "Carpeta de trabajo: $Dir"

    $git = Get-Command git.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    $usarGit = [bool]$git

    try {
        Write-ArchivoTexto (Join-Path $Dir '.aider.conf.yml')            (Get-ContenidoAiderConf $usarGit)
        Write-ArchivoTexto (Join-Path $Dir '.aider.model.settings.yml')  (Get-ContenidoModelSettings)
        Write-ArchivoTexto (Join-Path $Dir '.aider.model.metadata.json') (Get-ContenidoModelMetadata)
        Write-Ok '.aider.conf.yml (+ ajustes de modelo) creado.'

        Write-ArchivoTexto (Join-Path $Dir 'REGLAS_JUEGO.md') (Get-ContenidoReglas)
        Write-Ok 'REGLAS_JUEGO.md creado.'

        $index = Join-Path $Dir 'index.html'
        if (Test-Path -LiteralPath $index) {
            Write-Warn 'index.html ya existe: se conserva tu juego actual (no se sobrescribe).'
        } else {
            Write-ArchivoTexto $index (Get-ContenidoIndex)
            Write-Ok 'index.html (plantilla con canvas y requestAnimationFrame) creado.'
        }

        Write-ArchivoTexto (Join-Path $Dir 'INICIAR_AGENTE.bat') (Get-ContenidoLanzador) -Crlf
        Write-Ok 'INICIAR_AGENTE.bat creado.'

        Write-ArchivoTexto (Join-Path $Dir 'PROMPTS_SUGERIDOS.txt') (Get-ContenidoPrompts)
        Write-ArchivoTexto (Join-Path $Dir '.gitignore') (Get-ContenidoGitignore)
    } catch {
        Stop-Instalacion ("Error escribiendo los archivos del proyecto: {0}" -f $_.Exception.Message)
    }

    if ($usarGit) {
        if (-not (Test-Path -LiteralPath (Join-Path $Dir '.git'))) {
            & $git.Source -C $Dir init -q *> $null
            if ($LASTEXITCODE -eq 0) { Write-Ok 'Repositorio git local inicializado (Aider lo usa para el mapa del codigo).' }
            else { Write-Warn 'No se pudo inicializar git; Aider funcionara igual.' }
        }
    } else {
        Write-Info 'Git no esta instalado: Aider se configura con git: false (funciona igual).'
    }
}

function New-AccesoDirecto {
    param([string]$Dir)
    try {
        $escritorio = [Environment]::GetFolderPath('Desktop')
        if (-not $escritorio) { return }
        $lnk = Join-Path $escritorio 'Agente de Juegos IA.lnk'
        $sh = New-Object -ComObject WScript.Shell
        $s = $sh.CreateShortcut($lnk)
        $s.TargetPath = Join-Path $Dir 'INICIAR_AGENTE.bat'
        $s.WorkingDirectory = $Dir
        if ($script:OllamaExe) { $s.IconLocation = "$($script:OllamaExe),0" }
        $s.Description = 'Agente de Juegos IA (Aider + Ollama)'
        $s.Save()
        Write-Ok "Acceso directo en el Escritorio: $lnk"
    } catch {
        Write-Warn 'No se pudo crear el acceso directo en el Escritorio (no es grave).'
    }
}

# =====================================================================
#  Paso 8: Python y Aider
# =====================================================================
function Get-VersionPython {
    param([string]$Exe, [string[]]$Pre = @())
    try {
        $out = & $Exe @Pre -c 'import sys; print(sys.version_info[0], sys.version_info[1])' 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $out) { return $null }
        $p = ("$out").Trim() -split '\s+'
        return [version]('{0}.{1}' -f $p[0], $p[1])
    } catch { return $null }
}

function Find-PythonCompatible {
    # Aider requiere Python 3.10 - 3.12
    $cands = New-Object System.Collections.ArrayList
    $py = Get-Command py.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($py) {
        foreach ($v in @('3.12', '3.11', '3.10')) { [void]$cands.Add(@{ Exe = $py.Source; Pre = @("-$v") }) }
    }
    foreach ($n in @('python.exe', 'python3.exe')) {
        # Incluye el Python de la Microsoft Store; el alias "vacio" de WindowsApps
        # falla en la comprobacion de version y se descarta solo.
        Get-Command $n -All -ErrorAction SilentlyContinue |
            ForEach-Object { [void]$cands.Add(@{ Exe = $_.Source; Pre = @() }) }
    }
    foreach ($v in @('312', '311', '310')) {
        foreach ($base in @((Join-Path $env:LOCALAPPDATA 'Programs\Python'), $env:ProgramFiles)) {
            $p = Join-Path $base ("Python{0}\python.exe" -f $v)
            if (Test-Path -LiteralPath $p) { [void]$cands.Add(@{ Exe = $p; Pre = @() }) }
        }
    }
    foreach ($c in $cands) {
        $ver = Get-VersionPython $c.Exe $c.Pre
        if ($ver -and $ver -ge [version]'3.10' -and $ver -lt [version]'3.13') {
            $c.Version = $ver
            return $c
        }
    }
    return $null
}

function Install-PythonWinget {
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $winget) {
        Write-Warn 'winget no disponible: no se puede instalar Python automaticamente por esta via.'
        return
    }
    Write-Info 'Instalando Python 3.12 con winget (silencioso)...'
    $code = Invoke-Nativo $winget.Source @('install', '--id', 'Python.Python.3.12', '-e', '--silent', '--scope', 'user',
        '--accept-package-agreements', '--accept-source-agreements')
    if ($code -ne 0) {
        Write-Warn "winget devolvio $code con --scope user; se reintenta sin especificar scope."
        $null = Invoke-Nativo $winget.Source @('install', '--id', 'Python.Python.3.12', '-e', '--silent',
            '--accept-package-agreements', '--accept-source-agreements')
    }
    Update-SessionPath
}

function Install-AiderConUv {
    param([string]$Venv)
    Write-Info 'Plan B: usar "uv" para crear un venv con Python 3.12 descargado automaticamente.'
    $uv = Get-Command uv.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
    if (-not $uv) {
        $inst = Join-Path $env:TEMP 'uv-install.ps1'
        if (Save-Archivo 'https://astral.sh/uv/install.ps1' $inst) {
            $null = Invoke-Nativo 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $inst)
            Remove-Item -LiteralPath $inst -Force -ErrorAction SilentlyContinue
        }
        Update-SessionPath
        foreach ($p in @((Join-Path $env:USERPROFILE '.local\bin\uv.exe'), (Join-Path $env:USERPROFILE '.cargo\bin\uv.exe'))) {
            if (Test-Path -LiteralPath $p) { $uv = $p; break }
        }
    }
    if (-not $uv) {
        Write-Warn 'No se pudo instalar uv.'
        return $false
    }
    Write-Ok "uv disponible: $uv"
    if (Test-Path -LiteralPath $Venv) { Remove-Item -LiteralPath $Venv -Recurse -Force -ErrorAction SilentlyContinue }
    $code = Invoke-Nativo $uv @('venv', '--seed', '--python', '3.12', $Venv)
    if ($code -ne 0) { Write-Warn "uv venv fallo (codigo $code)."; return $false }
    $code = Invoke-Nativo $uv @('pip', 'install', '--python', (Join-Path $Venv 'Scripts\python.exe'), 'aider-chat')
    if ($code -ne 0) { Write-Warn "uv pip install aider-chat fallo (codigo $code)."; return $false }
    return (Test-Path -LiteralPath (Join-Path $Venv 'Scripts\aider.exe'))
}

function Install-Aider {
    param([string]$Dir)
    $venv   = Join-Path $Dir '.venv'
    $venvPy = Join-Path $venv 'Scripts\python.exe'
    $aider  = Join-Path $venv 'Scripts\aider.exe'

    if (Test-Path -LiteralPath $aider) {
        $v = & $aider --version 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Ok "Aider ya estaba instalado en el venv ($v)."
            return $true
        }
        Write-Warn 'Se encontro un .venv danado; se vuelve a crear.'
        Remove-Item -LiteralPath $venv -Recurse -Force -ErrorAction SilentlyContinue
    }

    $py = Find-PythonCompatible
    if (-not $py) {
        Write-Warn 'No se encontro Python 3.10 - 3.12 (requerido por Aider).'
        Install-PythonWinget
        $py = Find-PythonCompatible
    }

    $instalado = $false
    if ($py) {
        Write-Ok ("Python {0} encontrado: {1} {2}" -f $py.Version, $py.Exe, ($py.Pre -join ' '))
        & $py.Exe @($py.Pre) -m pip --version *> $null
        if ($LASTEXITCODE -eq 0) { Write-Ok 'pip disponible en el Python base.' }
        else { Write-Warn 'pip no esta en el Python base; el venv lo incorpora con ensurepip.' }

        Write-Info "Creando entorno virtual: $venv"
        $code = Invoke-Nativo $py.Exe (@($py.Pre) + @('-m', 'venv', $venv))
        if ($code -eq 0 -and (Test-Path -LiteralPath $venvPy)) {
            Write-Ok 'Entorno virtual creado.'
            $null = Invoke-Nativo $venvPy @('-m', 'pip', 'install', '--upgrade', '--disable-pip-version-check', 'pip')
            for ($i = 1; $i -le 2; $i++) {
                Write-Info "Instalando aider-chat en el venv (intento $i/2, puede tardar varios minutos)..."
                $code = Invoke-Nativo $venvPy @('-m', 'pip', 'install', '--upgrade', '--disable-pip-version-check', 'aider-chat')
                if ($code -eq 0 -and (Test-Path -LiteralPath $aider)) { $instalado = $true; break }
                Write-Warn "pip install aider-chat fallo (codigo $code)."
            }
        } else {
            Write-Warn "No se pudo crear el venv (codigo $code)."
        }
    }

    if (-not $instalado) { $instalado = Install-AiderConUv $venv }
    if (-not $instalado) { return $false }

    $v = & $aider --version 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Err 'Aider se instalo pero no arranca (aider --version fallo).'
        return $false
    }
    Write-Ok "Aider instalado en el venv: $v"
    return $true
}

# =====================================================================
#  Resumen final
# =====================================================================
function Show-Resumen {
    param([string]$Dir, [string]$ModeloBase, [string]$PerfilSel)
    Write-Host ''
    Write-Host '  ==============================================================' -ForegroundColor Green
    Write-Host '     INSTALACION COMPLETA'                                         -ForegroundColor Green
    Write-Host '  ==============================================================' -ForegroundColor Green
    Write-Host ''
    Write-Host '  Perfil:        ' -NoNewline -ForegroundColor White; Write-Host $script:Perfiles[$PerfilSel].Nombre
    Write-Host '  Modelo base:   ' -NoNewline -ForegroundColor White; Write-Host "$ModeloBase  ->  coder-html (contexto 16K, temp 0.2)"
    Write-Host '  Carpeta:       ' -NoNewline -ForegroundColor White; Write-Host $Dir -ForegroundColor Yellow
    Write-Host '  Lanzador:      ' -NoNewline -ForegroundColor White; Write-Host (Join-Path $Dir 'INICIAR_AGENTE.bat')
    Write-Host '                 (o el acceso directo "Agente de Juegos IA" del Escritorio)'
    Write-Host '  Log:           ' -NoNewline -ForegroundColor White; Write-Host $script:LogFile
    Write-Host ''
    Write-Host '  COMO USARLO' -ForegroundColor Cyan
    Write-Host '   1. Doble clic en INICIAR_AGENTE.bat.'
    Write-Host '   2. Cuando aparezca el prompt de Aider, pega el primer prompt de abajo.'
    Write-Host '   3. Abri index.html en el navegador y recarga (F5) tras cada cambio.'
    Write-Host '   4. Segui con las fases 2, 3 y 4 (estan en PROMPTS_SUGERIDOS.txt).'
    Write-Host ''
    Write-Host '  PRIMER PROMPT (copialo y pegalo dentro de Aider):' -ForegroundColor Cyan
    Write-Host '  --------------------------------------------------------------' -ForegroundColor DarkGray
    Write-Host '  Fase 1 de REGLAS_JUEGO.md: converti index.html en la base de un juego arcade de naves llamado "Astro Defensa". Fondo de estrellas animado en varias capas, nave del jugador dibujada con Canvas en la parte inferior, pantalla de titulo con "Presiona ENTER para empezar" y estados del juego (titulo, jugando, pausa con P, game over). Solo la fase 1.' -ForegroundColor Yellow
    Write-Host '  --------------------------------------------------------------' -ForegroundColor DarkGray
    Write-Host ''
    Write-Info 'Si "ollama" no se reconoce en otra terminal ya abierta, cerrala y abri una nueva.'
}

# =====================================================================
#  Programa principal
# =====================================================================
function Invoke-Instalacion {
    Show-Banner
    if (Test-EsAdmin) {
        Write-Warn 'Estas ejecutando como Administrador. Se recomienda una sesion normal (el entorno queda para este usuario).'
    }

    # 1. Hardware, perfil y destino
    Write-Paso 1 'Deteccion de hardware y perfil'
    $ram = Get-RamGB
    $perfilSel = Select-Perfil $ram
    $dir = Select-Destino
    Write-Ok "Carpeta elegida: $dir"
    Test-EspacioDisco

    # 2. Variables de entorno (antes de iniciar el servicio)
    Write-Paso 2 'Variables de entorno de Ollama'
    Set-OllamaEnv

    # 3. Ollama
    Write-Paso 3 'Instalacion de Ollama'
    Update-SessionPath
    Install-Ollama

    # 4. Servicio + healthcheck
    Write-Paso 4 'Inicio del servicio Ollama'
    Start-OllamaServicio

    # 5. Modelo base con fallback
    Write-Paso 5 'Descarga del modelo (con fallback automatico)'
    $cadena = @($script:Perfiles[$perfilSel].Modelos)
    if ($Modelo) {
        $cadena = @($Modelo.Trim()) + @($cadena | Where-Object { $_ -ne $Modelo.Trim() })
        Write-Info "Modelo pedido por parametro: $($Modelo.Trim()) (se prueba primero)"
    }
    $base = Get-ModeloBase $cadena
    if (-not $base) {
        Stop-Instalacion 'No se pudo descargar ningun modelo de la cadena. Revisa la conexion y el espacio en disco.'
    }

    # 6. Modelo custom
    Write-Paso 6 "Creacion del modelo custom '$script:ModeloCustom' (contexto 16K)"
    New-ModeloCustom $base
    Test-ModeloCustom

    # 7. Carpeta de trabajo
    Write-Paso 7 'Carpeta de trabajo y archivos del agente'
    New-ArchivosProyecto $dir
    New-AccesoDirecto $dir

    # 8. Python + Aider
    Write-Paso 8 'Python y Aider (entorno virtual dedicado)'
    if (-not (Install-Aider $dir)) {
        Stop-Instalacion 'No se pudo instalar Aider. Instala Python 3.12 desde https://www.python.org y volve a ejecutar este script.'
    }

    Show-Resumen $dir $base $perfilSel
    Wait-Tecla
}

# Permite cargar las funciones con ". .\instalar_agente.ps1" sin ejecutar la instalacion.
if ($MyInvocation.InvocationName -ne '.') {
    try {
        Invoke-Instalacion
        if (-not $script:ViaIex) { exit 0 }
    } catch {
        if (-not $script:Abortado) {
            try { Stop-Instalacion ("Error inesperado: {0}" -f $_.Exception.Message) } catch { }
        }
    }
}
