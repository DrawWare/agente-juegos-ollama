#!/usr/bin/env bash
# =====================================================================
#  instalar_agente.sh
#  Instalador autonomo del "Agente de Juegos IA" 100% offline (Ollama + Aider)
#  para Linux: Ubuntu / Debian / Arch / Fedora (y derivadas; openSUSE best-effort).
#
#  Uso:
#    curl -fsSL https://raw.githubusercontent.com/DrawWare/agente-juegos-ollama/main/instalar_agente.sh | bash
#    curl -fsSL .../instalar_agente.sh | bash -s -- --perfil 1 --si   # con opciones
#    bash instalar_agente.sh                     # interactivo
#    bash instalar_agente.sh --perfil 1 --si     # sin preguntas
#    bash instalar_agente.sh -p 2 -d ~/MisJuegos
#
#  Opciones:
#    -p, --perfil N     1 = 8 GB RAM (solo CPU), 2 = 16 GB RAM
#    -d, --destino DIR  carpeta de trabajo (por defecto ~/AgenteJuegos)
#    -m, --modelo M     modelo a probar primero (ej. qwen3.5:4b)
#    -y, --si           modo no interactivo (usa valores sugeridos)
#    -h, --ayuda        muestra esta ayuda
#
#  No lo ejecutes con sudo: el script pide sudo solo cuando hace falta.
# =====================================================================

set -uo pipefail

# ---------------------------------------------------------------------
#  Constantes
# ---------------------------------------------------------------------
OLLAMA_URL="http://127.0.0.1:11434"
MODELO_CUSTOM="coder-html"
TOTAL_PASOS=8
LOG="${TMPDIR:-/tmp}/instalar_agente_$(date +%Y%m%d_%H%M%S).log"

PERFIL_1_NOMBRE="Perfil 8 GB RAM (Solo CPU - Recomendado para bajos recursos)"
# qwen2.5-coder:3b primero: responde directo (sin bloque <think>), lo mas agil en CPU con 8 GB.
# qwen3.5:4b razona antes de escribir codigo: mejor calidad, pero mucho mas lento sin GPU (--modelo qwen3.5:4b).
PERFIL_1_MODELOS=("qwen2.5-coder:3b" "qwen3.5:4b" "phi4-mini:3.8b")
PERFIL_2_NOMBRE="Perfil 16 GB RAM (CPU potente / Core i7)"
# Los ultimos tres son ultimo recurso (cadena del perfil 8 GB) por si fallan los dos principales.
PERFIL_2_MODELOS=("qwen2.5-coder:7b" "qwen3.5:9b" "qwen2.5-coder:3b" "qwen3.5:4b" "phi4-mini:3.8b")

ENV_NOMBRES=("OLLAMA_KV_CACHE_TYPE" "OLLAMA_FLASH_ATTENTION" "OLLAMA_MAX_LOADED_MODELS")
ENV_VALORES=("q8_0" "1" "1")

PERFIL=""
DESTINO=""
MODELO=""
NO_INTERACTIVO=0
SUDO=""
PM=""
PY=""
UV=""
MODELO_BASE=""
WORKDIR=""

# ---------------------------------------------------------------------
#  Salida en consola y log
# ---------------------------------------------------------------------
if [ -t 1 ]; then
    C_OK=$'\033[1;32m'; C_INFO=$'\033[1;36m'; C_WARN=$'\033[1;33m'; C_ERR=$'\033[1;31m'
    C_PASO=$'\033[1;35m'; C_DIM=$'\033[2m'; C_BOLD=$'\033[1m'; C_RST=$'\033[0m'
else
    C_OK=""; C_INFO=""; C_WARN=""; C_ERR=""; C_PASO=""; C_DIM=""; C_BOLD=""; C_RST=""
fi

log()  { printf '%s [%s] %s\n' "$(date +%H:%M:%S)" "$1" "$2" >>"$LOG" 2>/dev/null; }
ok()   { printf '%s[OK]%s    %s\n'    "$C_OK"   "$C_RST" "$*"; log OK "$*"; }
info() { printf '%s[INFO]%s  %s\n'    "$C_INFO" "$C_RST" "$*"; log INFO "$*"; }
warn() { printf '%s[AVISO]%s %s\n'    "$C_WARN" "$C_RST" "$*"; log AVISO "$*"; }
err()  { printf '%s[ERROR]%s %s\n'    "$C_ERR"  "$C_RST" "$*" >&2; log ERROR "$*"; }
paso() {
    local titulo="==== [$1/$TOTAL_PASOS] $2 "
    while [ ${#titulo} -lt 70 ]; do titulo="$titulo="; done
    printf '\n%s%s%s\n' "$C_PASO" "$titulo" "$C_RST"
    log PASO "$1/$TOTAL_PASOS $2"
}
die() {
    err "$*"
    info "Detalle completo en el log: $LOG"
    exit 1
}

trap 'printf "\n"; err "Instalacion interrumpida por el usuario."; exit 130' INT TERM

tty_disponible() { ( : </dev/tty ) 2>/dev/null; }

# preguntar "Texto" "valor_por_defecto"  -> deja la respuesta en REPLY
preguntar() {
    if [ "$NO_INTERACTIVO" -eq 1 ] || ! tty_disponible; then
        REPLY="$2"
        return
    fi
    printf '%s' "$1" >/dev/tty
    IFS= read -r REPLY </dev/tty || REPLY=""
    [ -z "$REPLY" ] && REPLY="$2"
}

mostrar_ayuda() {
    if [ -f "${BASH_SOURCE[0]:-}" ]; then
        sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^#  \{0,1\}//'
    else
        # Ejecutado con "curl ... | bash": no hay archivo del que leer la cabecera.
        echo "Opciones: -p|--perfil 1|2  -d|--destino DIR  -m|--modelo MODELO  -y|--si  -h|--ayuda"
    fi
}

parsear_argumentos() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -p|--perfil)  [ $# -ge 2 ] || die "Falta el valor de $1"; PERFIL="$2"; shift 2 ;;
            -d|--destino) [ $# -ge 2 ] || die "Falta el valor de $1"; DESTINO="$2"; shift 2 ;;
            -m|--modelo)  [ $# -ge 2 ] || die "Falta el valor de $1"; MODELO="$2"; shift 2 ;;
            -y|--si|--yes) NO_INTERACTIVO=1; shift ;;
            -h|--ayuda|--help) mostrar_ayuda; exit 0 ;;
            *) die "Opcion desconocida: $1 (usa --ayuda)" ;;
        esac
    done
    if [ -n "$PERFIL" ] && [ "$PERFIL" != "1" ] && [ "$PERFIL" != "2" ]; then
        die "--perfil debe ser 1 o 2"
    fi
}

banner() {
    printf '\n%s' "$C_INFO"
    echo "  =============================================================="
    echo "     AGENTE DE JUEGOS IA - 100% OFFLINE (Ollama + Aider)"
    echo "     Instalador para Linux - PCs de 8 GB / 16 GB sin GPU"
    echo "  =============================================================="
    printf '%s\n' "$C_RST"
    info "Log de la instalacion: $LOG"
}

# ---------------------------------------------------------------------
#  Utilidades del sistema
# ---------------------------------------------------------------------
tiene() { command -v "$1" >/dev/null 2>&1; }
tiene_systemd() { [ -d /run/systemd/system ] && tiene systemctl; }
servicio_ollama_existe() { tiene_systemd && systemctl cat ollama.service >/dev/null 2>&1; }

preparar_sudo() {
    if [ "$(id -u)" -eq 0 ]; then
        if [ -n "${SUDO_USER:-}" ]; then
            die "No ejecutes este script con sudo. Correlo como tu usuario normal (sin sudo)."
        fi
        SUDO=""
        warn "Ejecutando como root: el entorno se creara en $HOME."
        return
    fi
    if ! tiene sudo; then
        die "Se necesita 'sudo' para instalar paquetes y Ollama. Instalalo o ejecuta como root."
    fi
    SUDO="sudo"
    info "Algunas tareas requieren permisos de administrador; puede pedirse tu contrasena."
    if ! sudo -v; then
        die "No se pudieron obtener permisos con sudo."
    fi
    # Mantener vivo el ticket de sudo mientras dure la instalacion
    ( while kill -0 "$$" 2>/dev/null; do sudo -n true 2>/dev/null; sleep 50; done ) &
}

detectar_gestor() {
    local distro="desconocida"
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        distro="$(. /etc/os-release && printf '%s' "${PRETTY_NAME:-${ID:-desconocida}}")"
    fi
    if tiene apt-get; then PM="apt"
    elif tiene dnf; then PM="dnf"
    elif tiene yum; then PM="yum"
    elif tiene pacman; then PM="pacman"
    elif tiene zypper; then PM="zypper"
    else PM=""
    fi
    if [ -n "$PM" ]; then
        ok "Distribucion: $distro (gestor de paquetes: $PM)"
    else
        warn "Distribucion: $distro - no se detecto un gestor de paquetes soportado."
    fi
}

APT_ACTUALIZADO=0
instalar_paquetes() {
    [ $# -eq 0 ] && return 0
    [ -z "$PM" ] && { warn "Sin gestor de paquetes: instala manualmente: $*"; return 1; }
    info "Instalando paquetes: $*"
    local rc=0
    case "$PM" in
        apt)
            if [ "$APT_ACTUALIZADO" -eq 0 ]; then
                $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -qq >>"$LOG" 2>&1 || warn "apt-get update fallo"
                APT_ACTUALIZADO=1
            fi
            $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" >>"$LOG" 2>&1 || rc=$?
            ;;
        dnf)    $SUDO dnf install -y -q "$@" >>"$LOG" 2>&1 || rc=$? ;;
        yum)    $SUDO yum install -y -q "$@" >>"$LOG" 2>&1 || rc=$? ;;
        pacman)
            $SUDO pacman -S --needed --noconfirm "$@" >>"$LOG" 2>&1 || rc=$?
            if [ $rc -ne 0 ]; then
                info "Reintentando con base de paquetes sincronizada (pacman -Syu)..."
                rc=0
                $SUDO pacman -Syu --needed --noconfirm "$@" >>"$LOG" 2>&1 || rc=$?
            fi
            ;;
        zypper) $SUDO zypper -n -q install "$@" >>"$LOG" 2>&1 || rc=$? ;;
    esac
    if [ $rc -ne 0 ] && [ $# -gt 1 ]; then
        # Reintento paquete por paquete para no perder todo por un nombre inexistente
        warn "Fallo la instalacion en grupo; se reintenta de a un paquete."
        local p
        for p in "$@"; do instalar_paquetes "$p" || warn "No se pudo instalar: $p"; done
        return 0
    fi
    return $rc
}

descargar() {  # descargar URL DESTINO
    curl -fsSL --retry 3 --connect-timeout 20 -o "$2" "$1" >>"$LOG" 2>&1
}

escribir_archivo() {  # escribir_archivo RUTA  (contenido por stdin; respalda si cambia)
    local destino="$1" tmp
    tmp="$(mktemp)" || return 1
    cat >"$tmp"
    if [ -f "$destino" ] && ! cmp -s "$tmp" "$destino"; then
        cp -f "$destino" "$destino.bak"
        info "Respaldo del archivo anterior: $(basename "$destino").bak"
    fi
    mv -f "$tmp" "$destino" && chmod 644 "$destino"
}

# ---------------------------------------------------------------------
#  Paso 1: hardware, perfil y destino
# ---------------------------------------------------------------------
RAM_GB="0"
detectar_ram() {
    if [ -r /proc/meminfo ]; then
        RAM_GB="$(awk '/^MemTotal:/ {printf "%.1f", $2/1024/1024}' /proc/meminfo)"
    fi
}

ram_mayor_o_igual() {  # ram_mayor_o_igual 15
    awk -v r="$RAM_GB" -v l="$1" 'BEGIN { exit !(r+0 >= l+0) }'
}

elegir_perfil() {
    local sugerido="1"
    ram_mayor_o_igual 15 && sugerido="2"

    echo
    if [ "$RAM_GB" != "0" ]; then
        printf '  %sRAM total detectada: %s GB%s\n' "$C_BOLD" "$RAM_GB" "$C_RST"
    else
        warn "No se pudo detectar la RAM; elegi el perfil manualmente."
    fi
    echo
    printf '  %s[1] %s%s\n' "$C_BOLD" "$PERFIL_1_NOMBRE" "$C_RST"
    printf '      %sqwen2.5-coder:3b (rapido, sin "pensar")  ->  fallback: qwen3.5:4b  ->  phi4-mini:3.8b%s\n' "$C_DIM" "$C_RST"
    printf '  %s[2] %s%s\n' "$C_BOLD" "$PERFIL_2_NOMBRE" "$C_RST"
    printf '      %sqwen2.5-coder:7b  ->  fallback: qwen3.5:9b%s\n' "$C_DIM" "$C_RST"
    echo
    printf '  %sSugerido para este equipo: [%s]%s\n' "$C_INFO" "$sugerido" "$C_RST"

    if [ -n "$PERFIL" ]; then
        info "Perfil recibido por parametro: [$PERFIL]"
    elif [ "$NO_INTERACTIVO" -eq 1 ] || ! tty_disponible; then
        PERFIL="$sugerido"
        info "Modo no interactivo: se usa el perfil sugerido [$PERFIL]"
    else
        while :; do
            preguntar "  Elegi una opcion [1/2] (ENTER = $sugerido): " "$sugerido"
            case "$REPLY" in
                1|2) PERFIL="$REPLY"; break ;;
                *) warn "Opcion invalida. Escribi 1 o 2." ;;
            esac
        done
        if [ "$PERFIL" = "2" ] && [ "$RAM_GB" != "0" ] && ! ram_mayor_o_igual 14; then
            warn "Elegiste el perfil de 16 GB pero el equipo tiene $RAM_GB GB: puede quedarse sin memoria o ir muy lento."
            preguntar "  Continuar igual con el perfil 2? [s/N]: " "n"
            case "$REPLY" in
                s|S|y|Y|si|SI|Si) ;;
                *) PERFIL="1"; info "Se usa el perfil 1 (8 GB)." ;;
            esac
        fi
    fi

    if [ "$PERFIL" = "1" ]; then
        ok "Perfil elegido: [1] $PERFIL_1_NOMBRE"
    else
        ok "Perfil elegido: [2] $PERFIL_2_NOMBRE"
    fi
}

ruta_escritorio() {
    local d=""
    if tiene xdg-user-dir; then d="$(xdg-user-dir DESKTOP 2>/dev/null || true)"; fi
    if [ -z "$d" ] || [ "$d" = "$HOME" ]; then
        if [ -d "$HOME/Escritorio" ]; then d="$HOME/Escritorio"; else d="$HOME/Desktop"; fi
    fi
    printf '%s' "$d"
}

elegir_destino() {
    local por_defecto="$HOME/AgenteJuegos" escritorio
    if [ -n "$DESTINO" ]; then
        WORKDIR="$DESTINO"
    elif [ "$NO_INTERACTIVO" -eq 1 ] || ! tty_disponible; then
        WORKDIR="$por_defecto"
    else
        escritorio="$(ruta_escritorio)/AgenteJuegos"
        echo
        printf '  %sDonde queres crear la carpeta de trabajo?%s\n' "$C_BOLD" "$C_RST"
        echo "  [1] $por_defecto  (por defecto)"
        echo "  [2] $escritorio"
        echo "  [3] Otra ruta"
        while :; do
            preguntar "  Opcion [1/2/3] (ENTER = 1): " "1"
            case "$REPLY" in
                1) WORKDIR="$por_defecto"; break ;;
                2) WORKDIR="$escritorio"; break ;;
                3)
                    REPLY=""
                    while [ -z "$REPLY" ]; do preguntar "  Ruta completa: " ""; done
                    WORKDIR="$REPLY"; break ;;
                *) warn "Opcion invalida." ;;
            esac
        done
    fi
    # Expandir ~ y normalizar a ruta absoluta
    case "$WORKDIR" in "~"*) WORKDIR="$HOME${WORKDIR#\~}" ;; esac
    case "$WORKDIR" in /*) ;; *) WORKDIR="$PWD/$WORKDIR" ;; esac
    ok "Carpeta elegida: $WORKDIR"
}

comprobar_disco() {
    local libre
    libre="$(df -Pk "$HOME" 2>/dev/null | awk 'NR==2 {printf "%.1f", $4/1024/1024}')"
    if [ -z "$libre" ]; then
        warn "No se pudo comprobar el espacio en disco."
    elif awk -v l="$libre" 'BEGIN { exit !(l+0 < 12) }'; then
        warn "Espacio libre en \$HOME: $libre GB. Se recomiendan al menos 12 GB (modelos + Aider)."
    else
        ok "Espacio libre en \$HOME: $libre GB"
    fi
}

# ---------------------------------------------------------------------
#  Dependencias base
# ---------------------------------------------------------------------
instalar_dependencias_base() {
    local faltan=()
    tiene curl || faltan+=("curl")
    tiene zstd || faltan+=("zstd")      # el instalador oficial de Ollama lo usa para descomprimir
    tiene git  || faltan+=("git")
    [ -r /etc/ssl/certs/ca-certificates.crt ] || [ -d /etc/pki/tls/certs ] || [ -d /etc/ssl/certs ] || faltan+=("ca-certificates")

    case "$PM" in
        pacman)
            tiene python3 || faltan+=("python")
            python3 -m pip --version >/dev/null 2>&1 || faltan+=("python-pip")
            ;;
        apt)
            tiene python3 || faltan+=("python3")
            python3 -c 'import venv, ensurepip' >/dev/null 2>&1 || faltan+=("python3-venv")
            python3 -m pip --version >/dev/null 2>&1 || faltan+=("python3-pip")
            ;;
        *)
            tiene python3 || faltan+=("python3")
            python3 -m pip --version >/dev/null 2>&1 || faltan+=("python3-pip")
            ;;
    esac

    if [ ${#faltan[@]} -eq 0 ]; then
        ok "Dependencias base presentes (curl, zstd, git, python3, pip)."
    else
        instalar_paquetes "${faltan[@]}" || warn "Algunas dependencias no se instalaron; se continua."
        hash -r
    fi
    tiene curl || die "curl es imprescindible y no se pudo instalar."
    ok "curl disponible."
}

# ---------------------------------------------------------------------
#  Paso 2: variables de entorno
# ---------------------------------------------------------------------
configurar_variables() {
    local i bloque f marca_ini="# >>> agente-juegos ollama >>>" marca_fin="# <<< agente-juegos ollama <<<"
    bloque="$marca_ini"
    for i in "${!ENV_NOMBRES[@]}"; do
        export "${ENV_NOMBRES[$i]}=${ENV_VALORES[$i]}"
        bloque="$bloque"$'\n'"export ${ENV_NOMBRES[$i]}=${ENV_VALORES[$i]}"
    done
    bloque="$bloque"$'\n'"$marca_fin"

    # Nivel usuario: shells de login, bash, zsh y sesiones systemd de usuario
    for f in "$HOME/.profile" "$HOME/.bashrc" "$HOME/.zshrc"; do
        if [ "$f" = "$HOME/.zshrc" ] && [ ! -f "$f" ]; then continue; fi
        touch "$f" 2>/dev/null || { warn "No se pudo escribir $f"; continue; }
        sed -i "/$marca_ini/,/$marca_fin/d" "$f"
        printf '\n%s\n' "$bloque" >>"$f"
        ok "Variables agregadas a $f"
    done
    if mkdir -p "$HOME/.config/environment.d" 2>/dev/null; then
        {
            for i in "${!ENV_NOMBRES[@]}"; do printf '%s=%s\n' "${ENV_NOMBRES[$i]}" "${ENV_VALORES[$i]}"; done
        } >"$HOME/.config/environment.d/90-ollama-agente.conf"
        ok "Variables agregadas a ~/.config/environment.d/90-ollama-agente.conf"
    fi

    # Nivel sistema: drop-in de systemd para el servicio ollama (se aplica aunque el servicio
    # todavia no exista, asi el servicio arranca ya con estas variables)
    if tiene_systemd; then
        local dropin_dir="/etc/systemd/system/ollama.service.d"
        if $SUDO mkdir -p "$dropin_dir" && {
            echo "[Service]"
            for i in "${!ENV_NOMBRES[@]}"; do printf 'Environment="%s=%s"\n' "${ENV_NOMBRES[$i]}" "${ENV_VALORES[$i]}"; done
        } | $SUDO tee "$dropin_dir/agente-juegos.conf" >/dev/null; then
            $SUDO systemctl daemon-reload >>"$LOG" 2>&1 || true
            ok "Variables agregadas al servicio systemd: $dropin_dir/agente-juegos.conf"
        else
            warn "No se pudo crear el drop-in de systemd para ollama."
        fi
    else
        info "Sin systemd: las variables se aplican al iniciar 'ollama serve' desde este script o el lanzador."
    fi

    for i in "${!ENV_NOMBRES[@]}"; do ok "${ENV_NOMBRES[$i]}=${ENV_VALORES[$i]}"; done
}

# ---------------------------------------------------------------------
#  Paso 3 y 4: Ollama
# ---------------------------------------------------------------------
api_ok() { curl -fsS -m 3 "$OLLAMA_URL/api/version" >/dev/null 2>&1; }

esperar_api() {  # esperar_api SEGUNDOS
    local i
    printf '        Esperando a la API de Ollama '
    for ((i = 0; i < $1; i++)); do
        if api_ok; then echo " listo"; return 0; fi
        printf '.'
        sleep 1
    done
    echo " sin respuesta"
    return 1
}

instalar_ollama() {
    if tiene ollama; then
        ok "Ollama ya esta instalado: $(command -v ollama)"
        return 0
    fi
    info "Instalando Ollama con el script oficial (https://ollama.com/install.sh)..."
    local tmp
    tmp="$(mktemp -d)"
    if descargar "https://ollama.com/install.sh" "$tmp/install.sh"; then
        # El script oficial pide sudo por su cuenta cuando no se ejecuta como root
        sh "$tmp/install.sh" 2>&1 | tee -a "$LOG"
    else
        warn "No se pudo descargar el script oficial de Ollama."
    fi
    rm -rf "$tmp"
    hash -r

    if ! tiene ollama && [ "$PM" = "pacman" ]; then
        warn "Plan B: instalar Ollama desde los repositorios de Arch (pacman)."
        instalar_paquetes ollama || true
        hash -r
    fi
    tiene ollama || die "No se pudo instalar Ollama. Revisa la conexion a internet y el log."
    ok "Ollama instalado: $(command -v ollama)"
}

iniciar_ollama() {
    if servicio_ollama_existe; then
        info "Reiniciando el servicio systemd 'ollama' para aplicar las variables..."
        $SUDO systemctl daemon-reload >>"$LOG" 2>&1 || true
        $SUDO systemctl enable ollama >>"$LOG" 2>&1 || warn "No se pudo habilitar el servicio al arranque."
        $SUDO systemctl restart ollama >>"$LOG" 2>&1 || warn "systemctl restart ollama devolvio error."
        if ! esperar_api 90; then
            warn "El servicio systemd no responde; se intenta 'ollama serve' manual."
            $SUDO systemctl stop ollama >>"$LOG" 2>&1 || true
            iniciar_ollama_manual
            return
        fi
        if systemctl show ollama -p Environment 2>/dev/null | grep -q "OLLAMA_KV_CACHE_TYPE=q8_0"; then
            ok "El servicio ollama tiene las variables de entorno aplicadas."
        else
            warn "No se pudo confirmar las variables en el servicio (revisa: systemctl show ollama -p Environment)."
        fi
    else
        iniciar_ollama_manual
    fi
    local ver
    ver="$(curl -fsS -m 3 "$OLLAMA_URL/api/version" 2>/dev/null | sed -n 's/.*"version":"\([^"]*\)".*/\1/p')"
    ok "Ollama ${ver:+$ver }respondiendo en $OLLAMA_URL"
}

iniciar_ollama_manual() {
    if api_ok; then
        info "Reiniciando 'ollama serve' para que tome las variables nuevas..."
        pkill -u "$(id -u)" -f "ollama serve" >/dev/null 2>&1 || true
        sleep 2
        if api_ok; then
            warn "Ollama sigue activo bajo otro usuario/proceso: no se pudo reiniciar (las variables podrian no aplicarse)."
            return 0
        fi
    fi
    mkdir -p "$HOME/.ollama"
    info "Iniciando 'ollama serve' en segundo plano (log: ~/.ollama/serve.log)..."
    nohup ollama serve >>"$HOME/.ollama/serve.log" 2>&1 &
    disown 2>/dev/null || true
    esperar_api 90 || die "Ollama no respondio en $OLLAMA_URL despues de 90 segundos (ver ~/.ollama/serve.log)."
}

# ---------------------------------------------------------------------
#  Paso 5 y 6: modelos
# ---------------------------------------------------------------------
modelo_local() { ollama show "$1" >/dev/null 2>&1; }

descargar_modelo_con_fallback() {
    local modelos=("$@") m intento
    info "Cadena de modelos: ${modelos[*]}"
    for m in "${modelos[@]}"; do
        if modelo_local "$m"; then
            ok "El modelo $m ya esta descargado."
            MODELO_BASE="$m"
            return 0
        fi
        for intento in 1 2; do
            info "Descargando $m (intento $intento/2). Puede tardar bastante segun tu conexion..."
            if ollama pull "$m" && modelo_local "$m"; then
                ok "Modelo descargado: $m"
                MODELO_BASE="$m"
                return 0
            fi
            warn "Fallo la descarga de $m."
            if ! api_ok; then
                warn "La API de Ollama dejo de responder; se reinicia."
                iniciar_ollama
            fi
            sleep 3
        done
        warn "Se descarta $m y se prueba el siguiente modelo de la cadena."
    done
    return 1
}

crear_modelo_custom() {
    local tmp
    tmp="$(mktemp -d)" || die "No se pudo crear un directorio temporal."
    printf 'FROM %s\nPARAMETER num_ctx 16384\nPARAMETER temperature 0.2\n' "$MODELO_BASE" >"$tmp/Modelfile"
    info "Modelfile temporal: FROM $MODELO_BASE / num_ctx 16384 / temperature 0.2"
    if ! ollama create "$MODELO_CUSTOM" -f "$tmp/Modelfile"; then
        rm -rf "$tmp"
        die "No se pudo crear el modelo $MODELO_CUSTOM."
    fi
    rm -rf "$tmp"
    modelo_local "$MODELO_CUSTOM" || die "El modelo $MODELO_CUSTOM no aparece despues de crearlo."
    ok "Modelo custom '$MODELO_CUSTOM' creado (contexto 16K). Modelfile temporal eliminado."
}

probar_modelo_custom() {
    info "Prueba rapida del modelo (lo carga en RAM una vez; puede tardar 1-3 minutos)..."
    if curl -fsS -m 600 "$OLLAMA_URL/api/generate" \
        -H 'Content-Type: application/json' \
        -d "{\"model\":\"$MODELO_CUSTOM\",\"prompt\":\"Responde solo con la palabra OK\",\"stream\":false,\"keep_alive\":0,\"options\":{\"num_predict\":16}}" \
        >>"$LOG" 2>&1; then
        echo >>"$LOG"
        ok "El modelo carga y responde correctamente."
    else
        warn "La prueba del modelo fallo. Puede ser falta de RAM libre: cerra programas pesados antes de usar el agente."
    fi
}

# ---------------------------------------------------------------------
#  Paso 7: carpeta de trabajo y archivos
# ---------------------------------------------------------------------
contenido_aider_conf() {  # contenido_aider_conf true|false
    cat <<'EOF'
# Configuracion de Aider generada por instalar_agente.sh
# Modelo local servido por Ollama (contexto de 16K definido en el Modelfile de coder-html)
model: ollama_chat/coder-html
weak-model: ollama_chat/coder-html
edit-format: diff
auto-commits: false
dirty-commits: false
map-tokens: 512

# Los ajustes del modelo local (.aider.model.settings.yml y .aider.model.metadata.json,
# contexto fijo de 16K) los pasa iniciar_agente.sh con ruta absoluta: Aider corre dentro
# de la carpeta de cada juego y no los buscaria en esta carpeta.
set-env:
  - OLLAMA_API_BASE=http://127.0.0.1:11434

# Experiencia 100% offline y sin preguntas innecesarias
EOF
    printf 'git: %s\n' "$1"
    cat <<'EOF'
chat-language: Spanish
show-model-warnings: false
check-update: false
show-release-notes: false
analytics-disable: true
suggest-shell-commands: false
detect-urls: false
EOF
}

contenido_model_settings() {
    cat <<'EOF'
# Ajustes de Aider para el modelo local coder-html
- name: ollama_chat/coder-html
  edit_format: diff
  use_repo_map: true
  use_temperature: 0.2
  reasoning_tag: think
  extra_params:
    num_ctx: 16384
EOF
}

contenido_model_metadata() {
    cat <<'EOF'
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
EOF
}

contenido_reglas() {
    cat <<'EOF'
# REGLAS DE HIERRO DEL AGENTE (modelos chicos de 3B-4B)

Sos un programador experto en videojuegos HTML5. Trabajás con un modelo chico: avanzá de a UN paso, con
cambios mínimos y verificables. Cumplí TODAS estas reglas en CADA respuesta.

## Los archivos del juego
- `index.html`: estructura (canvas de 800x600) y carga de scripts. Es de solo lectura.
- `style.css`: estilos de la página (fondo y canvas centrado).
- `sistemas.js`: kit YA PROGRAMADO y probado. Es de solo lectura. Ofrece:
  - `Input.keys['ArrowLeft']`, `Input.keys['Space']`, `Input.keys['KeyA']`...: `true` mientras la tecla está apretada.
  - `Input.justPressed('Enter')`: `true` una sola vez por pulsación (para empezar, pausar o reiniciar).
  - `collideAABB(a, b)`: `true` si los rectángulos `{x, y, w, h}` se tocan.
  - `Particles.emit(x, y, color, count)`: explosiones y chispas. `gameLoop()` ya llama a `Particles.update()` y `Particles.draw(ctx)`.
  - `AudioFX.shoot()`, `AudioFX.explosion()`, `AudioFX.hit()`, `AudioFX.point()`: sonidos sintetizados, sin archivos. Se activan solos con la primera tecla.
- `game.js`: TU archivo de trabajo. Tiene `CONFIG`, `state` y funciones esqueleto con `/* TODO */`. `gameLoop()` ya funciona: limpia la pantalla y llama a cada función en cada frame. Cada `update...()` mueve Y dibuja lo suyo.

## Las 8 reglas de hierro
1. **Un solo paso por turno.** Implementá ÚNICAMENTE la capa o la función `/* TODO */` que se pide. Nunca el juego entero de golpe; no adelantes capas.
2. **Usá `sistemas.js` sin reescribirlo.** `Input`, `collideAABB`, `Particles` y `AudioFX` ya existen: llamalos desde `game.js`. Nunca los vuelvas a programar ni los copies dentro de `game.js`.
3. **Cero números mágicos.** Todo valor ajustable (velocidades, tamaños, vidas, tiempos, colores) va dentro de `CONFIG` y se usa como `CONFIG.nombre`. Si falta uno, agregalo a `CONFIG`.
4. **Ediciones mínimas (diff estricto).** Usá bloques SEARCH/REPLACE chicos, con el SEARCH copiado EXACTO del archivo actual (mismos espacios). Nunca reescribas un archivo completo, nunca uses `...` ni `// resto igual`, nunca borres lo que ya funciona. Si `game.js` supera ~180 líneas, proponé mover la lógica de enemigos o niveles a un archivo nuevo `enemies.js`, enlazado en `index.html` entre `sistemas.js` y `game.js` (para editar `index.html` pedile al usuario que escriba `/add index.html`).
5. **Mantené la memoria del archivo.** Al terminar cada cambio importante, actualizá la línea 1 de `game.js` (`// ESTADO ACTUAL: ...`) con un resumen de 1 línea de lo que ya funciona. Así, si el usuario limpia el chat con `/clear`, se retoma desde ahí.
6. **Test visual obligatorio.** Terminá SIEMPRE tu respuesta, después de cualquier edición, con este formato breve:
   **Qué deberías ver ahora:** 1-2 frases que describan exactamente lo que aparece al abrir o recargar `index.html` (F5).
   **Checklist de prueba:**
   - [ ] 2 o 3 puntos que el usuario pueda verificar, por ejemplo: la nave se mueve izquierda/derecha sin salirse del borde.
7. **Se abre con doble clic, sin servidor.** Scripts clásicos (`<script src="...">`), nunca `type="module"`, `import`, `export`, `require` ni `fetch`: desde `file://` el navegador los bloquea con un error CORS. Sin librerías, CDNs, imágenes ni archivos de audio: todo se dibuja con Canvas 2D y suena con `AudioFX`. Los scripts comparten el ámbito global: no declares en `game.js` un nombre que ya existe en `sistemas.js`.
8. **Respuestas cortas, en español.** Antes del código, máximo 2 líneas sobre qué vas a cambiar. No pidas permiso ni hagas preguntas si la consigna es clara: implementá directamente. JavaScript moderno con `const`/`let` (nada de `var`) y un solo `requestAnimationFrame`: el de `gameLoop()`.
EOF
}

contenido_index() {
    cat <<'EOF'
<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Mi Juego</title>
<link rel="stylesheet" href="style.css">
</head>
<body>
<canvas id="game" width="800" height="600"></canvas>
<!-- Scripts clasicos (SIN type="module") y en este orden: asi el juego abre con doble clic, sin servidor. -->
<!-- Si game.js crece, enemies.js se carga entre sistemas.js y game.js. -->
<script src="sistemas.js"></script>
<script src="game.js"></script>
</body>
</html>
EOF
}

contenido_style() {
    cat <<'EOF'
/* style.css: reset basico, fondo oscuro y canvas centrado. */
* {
  box-sizing: border-box;
}

html, body {
  margin: 0;
  padding: 0;
  height: 100%;
  background: #05070b;
}

body {
  display: flex;
  align-items: center;
  justify-content: center;
  overflow: hidden;
  font-family: monospace;
  color: #e6e6e6;
}

canvas {
  display: block;
  border: 1px solid #1f2a3a;
  box-shadow: 0 0 24px rgba(0, 0, 0, 0.6);
}
EOF
}

contenido_sistemas() {
    cat <<'EOF'
'use strict';
// sistemas.js: kit pre-armado y probado. NO lo reescribas: usalo desde game.js.
//   Input        teclado (Input.keys['ArrowLeft'], Input.keys['Space'], Input.justPressed('Enter'))
//   collideAABB  colision entre rectangulos {x, y, w, h}
//   Particles    explosiones y chispas (Particles.emit(x, y, color, count))
//   AudioFX      sonidos sintetizados (AudioFX.shoot(), explosion(), hit(), point())

// ===== INPUT =====
const Input = {
  keys: {},
  usadas: {},
  // true una sola vez por pulsacion (ideal para Enter, pausa o reiniciar)
  justPressed(code) {
    if (this.keys[code] && !this.usadas[code]) {
      this.usadas[code] = true;
      return true;
    }
    return false;
  }
};

const TECLAS_SIN_SCROLL = ['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Space'];

window.addEventListener('keydown', (e) => {
  Input.keys[e.code] = true;
  if (TECLAS_SIN_SCROLL.includes(e.code)) e.preventDefault();
  AudioFX.unlock();
});

window.addEventListener('keyup', (e) => {
  Input.keys[e.code] = false;
  Input.usadas[e.code] = false;
});

// ===== COLISIONES =====
// true si los rectangulos a y b ({x, y, w, h}) se superponen
function collideAABB(a, b) {
  return a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y;
}

// ===== PARTICULAS =====
const Particles = {
  list: [],
  emit(x, y, color = '#ffaa33', count = 20) {
    for (let i = 0; i < count; i++) {
      const angulo = Math.random() * Math.PI * 2;
      const velocidad = 1 + Math.random() * 3;
      const vida = 30 + Math.random() * 20;
      this.list.push({
        x, y, color,
        vx: Math.cos(angulo) * velocidad,
        vy: Math.sin(angulo) * velocidad,
        life: vida,
        maxLife: vida,
        size: 2 + Math.random() * 2
      });
    }
  },
  update() {
    for (const p of this.list) {
      p.x += p.vx;
      p.y += p.vy;
      p.vx *= 0.96;
      p.vy *= 0.96;
      p.life--;
    }
    this.list = this.list.filter((p) => p.life > 0);
  },
  draw(ctx) {
    for (const p of this.list) {
      ctx.globalAlpha = Math.max(p.life / p.maxLife, 0);
      ctx.fillStyle = p.color;
      ctx.fillRect(p.x - p.size / 2, p.y - p.size / 2, p.size, p.size);
    }
    ctx.globalAlpha = 1;
  },
  clear() {
    this.list = [];
  }
};

// ===== AUDIO (Web Audio API, sin archivos) =====
const AudioFX = {
  ac: null,
  volume: 0.15,
  // El navegador solo permite sonido despues de una tecla: Input lo llama solo.
  unlock() {
    if (!this.ac) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return;
      this.ac = new AC();
    }
    if (this.ac.state === 'suspended') this.ac.resume();
  },
  // Tono con barrido opcional de frecuencia (desde -> hasta), duracion y retraso en segundos.
  tone(desde, duracion, tipo = 'square', volumen = this.volume, hasta = desde, retraso = 0) {
    if (!this.ac) return;
    const t = this.ac.currentTime + retraso;
    const osc = this.ac.createOscillator();
    const gan = this.ac.createGain();
    osc.type = tipo;
    osc.frequency.setValueAtTime(desde, t);
    osc.frequency.exponentialRampToValueAtTime(Math.max(hasta, 1), t + duracion);
    gan.gain.setValueAtTime(volumen, t);
    gan.gain.exponentialRampToValueAtTime(0.0001, t + duracion);
    osc.connect(gan);
    gan.connect(this.ac.destination);
    osc.start(t);
    osc.stop(t + duracion);
  },
  // Ruido blanco que se apaga solo (explosiones, golpes).
  noise(duracion, volumen = this.volume) {
    if (!this.ac) return;
    const muestras = Math.floor(this.ac.sampleRate * duracion);
    const buffer = this.ac.createBuffer(1, muestras, this.ac.sampleRate);
    const datos = buffer.getChannelData(0);
    for (let i = 0; i < muestras; i++) {
      datos[i] = (Math.random() * 2 - 1) * (1 - i / muestras);
    }
    const fuente = this.ac.createBufferSource();
    const gan = this.ac.createGain();
    gan.gain.value = volumen;
    fuente.buffer = buffer;
    fuente.connect(gan);
    gan.connect(this.ac.destination);
    fuente.start();
  },
  shoot() {
    this.tone(880, 0.08, 'square', 0.08, 440);
  },
  explosion() {
    this.noise(0.35, 0.3);
    this.tone(140, 0.3, 'sawtooth', 0.1, 40);
  },
  hit() {
    this.tone(260, 0.18, 'square', 0.15, 90);
  },
  point() {
    this.tone(660, 0.06, 'square', 0.1);
    this.tone(990, 0.1, 'square', 0.1, 990, 0.06);
  }
};
EOF
}

contenido_game() {
    cat <<'EOF'
// ESTADO ACTUAL: Plantilla vacia lista para Capa 1
'use strict';
// game.js: el juego. Implementa UNA funcion /* TODO */ por turno (ver REGLAS_JUEGO.md).
// Usa el kit de sistemas.js: Input, collideAABB, Particles y AudioFX.

// ===== CONFIG: todo valor ajustable va aca (cero numeros magicos) =====
const CONFIG = {
  width: 800,
  height: 600,
  bgColor: '#0b0e14',
  playerSpeed: 5,
  bulletSpeed: 8,
  enemySpeed: 2,
  spawnRate: 60,
  maxLives: 3
};

// ===== ESTADO =====
const state = {
  screen: 'MENU', // 'MENU', 'PLAYING' o 'GAMEOVER' (se conecta en la Capa 6)
  score: 0,
  lives: CONFIG.maxLives,
  frame: 0,
  player: null,   // lo crea initGame(): { x, y, w, h }
  bullets: [],
  enemies: []
};

const canvas = document.getElementById('game');
const ctx = canvas.getContext('2d');
canvas.width = CONFIG.width;
canvas.height = CONFIG.height;

// ===== FUNCIONES DEL JUEGO (cada update mueve Y dibuja lo suyo) =====

// Prepara una partida nueva: jugador, listas vacias, puntaje y vidas.
function initGame() {
  /* TODO Capa 1: crear state.player { x, y, w, h } abajo al centro */
}

// Mueve al jugador con Input.keys y lo dibuja.
function updatePlayer() {
  /* TODO Capa 1 */
}

// Dispara con Space (con cooldown), mueve, dibuja y borra las balas que salen.
function updateBullets() {
  /* TODO Capa 2 */
}

// Crea un enemigo cada CONFIG.spawnRate frames, los mueve y los dibuja.
function updateEnemies() {
  /* TODO Capa 3 */
}

// Balas contra enemigos y enemigos contra el jugador, con collideAABB.
function checkCollisions() {
  /* TODO Capa 4 */
}

// Puntaje y vidas arriba en pantalla.
function drawHUD() {
  /* TODO Capa 5 */
}

// ===== BUCLE PRINCIPAL (ya funciona) =====
function gameLoop() {
  state.frame++;
  ctx.fillStyle = CONFIG.bgColor;
  ctx.fillRect(0, 0, CONFIG.width, CONFIG.height);

  // Capa 6: aca se decide que actualizar segun state.screen.
  updatePlayer();
  updateBullets();
  updateEnemies();
  checkCollisions();
  Particles.update();
  Particles.draw(ctx);
  drawHUD();

  if (!state.player) {
    // Aviso de plantilla: desaparece solo cuando initGame() crea al jugador (Capa 1).
    ctx.fillStyle = '#3f3';
    ctx.font = '20px monospace';
    ctx.textAlign = 'center';
    ctx.fillText('Plantilla lista: pedile la Capa 1 a Aider', CONFIG.width / 2, CONFIG.height / 2);
  }

  requestAnimationFrame(gameLoop);
}

initGame();
requestAnimationFrame(gameLoop);
EOF
}

contenido_lanzador() {
    cat <<'EOF'
#!/usr/bin/env bash
# Lanzador del Agente de Juegos IA (Aider + Ollama). Generado por instalar_agente.sh
set -uo pipefail
shopt -s nullglob

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR" || exit 1

export OLLAMA_KV_CACHE_TYPE=q8_0
export OLLAMA_FLASH_ATTENTION=1
export OLLAMA_MAX_LOADED_MODELS=1
export OLLAMA_API_BASE="http://127.0.0.1:11434"

if [ -t 1 ]; then
    C_OK=$'\033[1;32m'; C_INFO=$'\033[1;36m'; C_WARN=$'\033[1;33m'; C_ERR=$'\033[1;31m'; C_RST=$'\033[0m'
else
    C_OK=""; C_INFO=""; C_WARN=""; C_ERR=""; C_RST=""
fi
ok()   { printf '%s[OK]%s    %s\n'   "$C_OK"   "$C_RST" "$*"; }
info() { printf '%s[INFO]%s  %s\n'   "$C_INFO" "$C_RST" "$*"; }
warn() { printf '%s[AVISO]%s %s\n'   "$C_WARN" "$C_RST" "$*"; }
fail() { printf '%s[ERROR]%s %s\n'   "$C_ERR"  "$C_RST" "$*" >&2; exit 1; }

api_ok() { curl -fsS -m 2 "$OLLAMA_API_BASE/api/version" >/dev/null 2>&1; }

echo
echo "  =========================================="
echo "    AGENTE DE JUEGOS IA  (Aider + Ollama)"
echo "  =========================================="
echo

command -v ollama >/dev/null 2>&1 || fail "No se encontro Ollama. Ejecuta de nuevo instalar_agente.sh"
command -v curl   >/dev/null 2>&1 || fail "Falta curl. Ejecuta de nuevo instalar_agente.sh"

# 1. Verificar o levantar el servidor de Ollama
if api_ok; then
    ok "Ollama ya esta corriendo."
else
    if [ -d /run/systemd/system ] && systemctl cat ollama.service >/dev/null 2>&1; then
        info "Iniciando el servicio ollama (systemd)..."
        systemctl start ollama 2>/dev/null || sudo systemctl start ollama 2>/dev/null || true
        sleep 2
    fi
    if ! api_ok; then
        info "Iniciando 'ollama serve' en segundo plano (log: ~/.ollama/serve.log)..."
        mkdir -p "$HOME/.ollama"
        nohup ollama serve >>"$HOME/.ollama/serve.log" 2>&1 &
        disown 2>/dev/null || true
    fi
    for _ in $(seq 1 60); do
        api_ok && break
        sleep 1
    done
    api_ok || fail "Ollama no respondio en $OLLAMA_API_BASE tras 60 segundos."
    ok "Ollama iniciado."
fi

# 2. Verificar el modelo custom
ollama show coder-html >/dev/null 2>&1 || fail "No existe el modelo 'coder-html'. Ejecuta de nuevo instalar_agente.sh"
ok "Modelo coder-html disponible."

# 3. Activar el entorno virtual de Aider
[ -f "$DIR/.venv/bin/activate" ] || fail "No se encontro el entorno virtual .venv. Ejecuta de nuevo instalar_agente.sh"
# shellcheck disable=SC1091
. "$DIR/.venv/bin/activate"
command -v aider >/dev/null 2>&1 || fail "Aider no esta instalado en .venv. Ejecuta de nuevo instalar_agente.sh"

# 4. Elegir un juego existente o crear uno nuevo
#    Nombres nuevos: letras sin acentos, numeros, guion y guion bajo (max. 40), empezando por letra o numero.
LETRAS='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
nombre_valido() { [[ "$1" =~ ^[$LETRAS][${LETRAS}_-]{0,39}$ ]]; }

JUEGOS=()
for d in "$DIR"/*/; do
    n="$(basename "$d")"
    case "$n" in _*|.*) continue ;; esac
    JUEGOS+=("$n")
done

echo "  =========================================="
echo "    TUS JUEGOS (carpetas dentro de AgenteJuegos)"
echo "  =========================================="
[ ${#JUEGOS[@]} -eq 0 ] && echo "    Todavia no hay ninguno."
for i in "${!JUEGOS[@]}"; do printf '    [%d] %s\n' $((i + 1)) "${JUEGOS[$i]}"; done
echo
echo "  - Escribi el NUMERO de un juego para seguir editandolo, o"
echo "  - el NOMBRE de un juego nuevo: letras sin acentos, numeros y guiones."
echo "    Ejemplo: astro-defensa  (los espacios se cambian por guiones)"
echo
defecto=1
[ ${#JUEGOS[@]} -eq 0 ] && defecto="mi-primer-juego"

JUEGO=""
while [ -z "$JUEGO" ]; do
    read -r -p "  Numero o nombre (ENTER = $defecto): " resp || fail "Entrada cancelada."
    resp="${resp:-$defecto}"
    resp="${resp//\"/}"
    if [[ "$resp" =~ ^[0-9]+$ ]]; then
        if (( 10#$resp >= 1 && 10#$resp <= ${#JUEGOS[@]} )); then
            JUEGO="${JUEGOS[$((10#$resp - 1))]}"
        else
            warn "No hay un juego con el numero $resp."
        fi
        continue
    fi
    resp="${resp// /-}"
    if nombre_valido "$resp"; then
        JUEGO="$resp"
    else
        warn "Nombre no valido. Usa letras sin acentos, numeros y guiones, empezando por letra o numero (max. 40)."
    fi
done

if [ -d "$DIR/$JUEGO" ]; then
    info "Se abre el juego: $JUEGO"
else
    [ -f "$DIR/_plantilla/game.js" ] || fail "Falta la carpeta _plantilla. Ejecuta de nuevo instalar_agente.sh"
    { mkdir -p "$DIR/$JUEGO" && cp -R "$DIR/_plantilla/." "$DIR/$JUEGO/"; } || fail "No se pudo crear la carpeta del juego $JUEGO."
    ok "Juego nuevo creado desde la plantilla: $JUEGO"
fi
cd "$DIR/$JUEGO" || fail "No se pudo entrar a la carpeta del juego $JUEGO."
if command -v git >/dev/null 2>&1 && [ ! -d .git ]; then
    git init -q >/dev/null 2>&1 || true
fi

# 5. Presupuesto de contexto: solo game.js (y enemies.js) se editan; el resto es de referencia
LEER=(--read ../REGLAS_JUEGO.md)
EDITAR=()
if [ -f game.js ]; then
    [ -f index.html ] && LEER+=(--read index.html)
else
    [ -f index.html ] && EDITAR+=(index.html)   # juego viejo de un solo archivo
fi
[ -f sistemas.js ] && LEER+=(--read sistemas.js)
for f in game.js enemies.js audio.js entities.js; do   # audio.js/entities.js: juegos de la version anterior
    [ -f "$f" ] && EDITAR+=("$f")
done

# 6. Abrir el juego en el navegador y lanzar Aider
if [ -f index.html ] && command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$PWD/index.html" >/dev/null 2>&1 &
    disown 2>/dev/null || true
    info "index.html se abrio en el navegador. Recarga con F5 tras cada cambio."
else
    info "Abri $PWD/index.html en el navegador. Recarga con F5 tras cada cambio."
fi
info "Para editar: ${EDITAR[*]:-ninguno}   (lo demas se carga solo como referencia)"
info "Las 7 capas para pedir estan en $DIR/PROMPTS_SUGERIDOS.txt. Escribi /exit para salir."
echo
echo "  ------------------------------------------------------------------------------"
printf '   %sTip:%s Si la IA se vuelve lenta o pierde el hilo tras muchos turnos, escribe\n' "$C_WARN" "$C_RST"
echo "        /clear dentro de Aider para limpiar el historial sin perder tu codigo."
echo "  ------------------------------------------------------------------------------"
echo
# La config y los ajustes del modelo viven en la carpeta raiz: se pasan con ruta absoluta.
exec aider --config "$DIR/.aider.conf.yml" \
    --model-settings-file "$DIR/.aider.model.settings.yml" \
    --model-metadata-file "$DIR/.aider.model.metadata.json" \
    "${LEER[@]}" "${EDITAR[@]}" "$@"
EOF
}

contenido_gitignore() {
    cat <<'EOF'
.aider*
*.bak
EOF
}

contenido_prompts() {
    cat <<'EOF'
PROMPTS SUGERIDOS: EL JUEGO EN 7 CAPAS (copialas en Aider de a una, en orden)
==============================================================================

Cada capa es un pedido chico sobre game.js, que ya trae el esqueleto (CONFIG, state
y funciones /* TODO */) y usa el kit de sistemas.js (Input, collideAABB, Particles, AudioFX).

Despues de CADA capa:
  1. Recarga index.html en el navegador (F5).
  2. Revisa el "Checklist de prueba" con el que termina la respuesta de la IA.
  3. Si algo falla, contale el problema con palabras simples o pega el error de la
     consola (F12) ANTES de pasar a la siguiente capa.

Tip: si la IA se vuelve lenta o pierde el hilo tras muchos turnos, escribi /clear
dentro de Aider. Borra el historial del chat pero NO tu codigo, y la linea
"// ESTADO ACTUAL:" de game.js le recuerda a la IA por donde iba.

--- CAPA 1: Jugador ---
Implementa initGame() y updatePlayer() en game.js usando Input.keys. Dibuja la nave del jugador como un triangulo cian abajo y haz que se mueva izquierda/derecha sin salirse de CONFIG.width.

--- CAPA 2: Disparos ---
Implementa updateBullets(). Al presionar Space con cooldown, crea disparos amarillos desde la nave hacia arriba y eliminalos al salir por arriba.

--- CAPA 3: Un enemigo ---
Implementa updateEnemies() para que aparezca 1 tipo de enemigo rojo bajando desde arriba cada CONFIG.spawnRate frames.

--- CAPA 4: Colisiones ---
Implementa checkCollisions() usando collideAABB de sistemas.js para destruir enemigos con balas (sumando puntos y llamando a Particles.emit y AudioFX.explosion) y restar vidas si tocan al jugador.

--- CAPA 5: HUD y vidas ---
Implementa drawHUD() para mostrar puntuacion y vidas arriba en pantalla.

--- CAPA 6: Estados del juego ---
Conecta state.screen ('MENU', 'PLAYING', 'GAMEOVER') para iniciar con Enter y reiniciar al perder todas las vidas.

--- CAPA 7: Pulido ---
Agrega sonido de disparo con AudioFX.shoot(), estrellas de fondo en movimiento y ajusta CONFIG para que sea divertido.

--- OTRO JUEGO ---
Las mismas 7 capas sirven para otras ideas: cambia "nave", "disparos" y "enemigo" por lo
que quieras (un gato que salta plataformas, una pelota que rompe ladrillos...).
Mantene el orden y un solo pedido por capa.
EOF
}

escribir_plantilla() {  # escribir_plantilla DIR  (se regenera desde cero: se copia a cada juego nuevo)
    local d="$1"
    case "$d" in */_plantilla) rm -rf "$d" ;; esac
    mkdir -p "$d" || return 1
    contenido_index     >"$d/index.html" &&
    contenido_style     >"$d/style.css" &&
    contenido_sistemas  >"$d/sistemas.js" &&
    contenido_game      >"$d/game.js" &&
    contenido_gitignore >"$d/.gitignore"
}

git_juego() {  # git_juego DIR  (un repo por juego: el mapa de codigo de Aider no mezcla juegos)
    [ "$1" ] && tiene git && [ ! -d "$1/.git" ] || return 0
    git -C "$1" init -q >>"$LOG" 2>&1 || warn "No se pudo inicializar git en $1; Aider funcionara igual."
}

crear_archivos_proyecto() {
    mkdir -p "$WORKDIR" || die "No se pudo crear la carpeta $WORKDIR"
    ok "Carpeta de trabajo: $WORKDIR"

    local usar_git="false" plantilla="$WORKDIR/_plantilla" primero="$WORKDIR/mi-primer-juego" viejo n
    tiene git && usar_git="true"

    # Archivos compartidos por todos los juegos (en la carpeta raiz)
    contenido_aider_conf "$usar_git" | escribir_archivo "$WORKDIR/.aider.conf.yml"            || die "Error escribiendo .aider.conf.yml"
    contenido_model_settings         | escribir_archivo "$WORKDIR/.aider.model.settings.yml"  || die "Error escribiendo .aider.model.settings.yml"
    contenido_model_metadata         | escribir_archivo "$WORKDIR/.aider.model.metadata.json" || die "Error escribiendo .aider.model.metadata.json"
    ok ".aider.conf.yml (+ ajustes de modelo) creado."

    contenido_reglas | escribir_archivo "$WORKDIR/REGLAS_JUEGO.md" || die "Error escribiendo REGLAS_JUEGO.md"
    ok "REGLAS_JUEGO.md creado (las 8 reglas de hierro para modelos chicos)."

    contenido_lanzador | escribir_archivo "$WORKDIR/iniciar_agente.sh" || die "Error escribiendo iniciar_agente.sh"
    chmod +x "$WORKDIR/iniciar_agente.sh" || die "No se pudo dar permiso de ejecucion a iniciar_agente.sh"
    ok "iniciar_agente.sh creado (menu de juegos; solo game.js se edita)."

    contenido_prompts | escribir_archivo "$WORKDIR/PROMPTS_SUGERIDOS.txt" || warn "No se pudo escribir PROMPTS_SUGERIDOS.txt"
    ok "PROMPTS_SUGERIDOS.txt creado (el juego en 7 capas)."

    # Plantilla que el lanzador copia para cada juego nuevo (el lanzador la omite del menu)
    escribir_plantilla "$plantilla" || die "Error escribiendo la plantilla en $plantilla"
    ok "_plantilla/ (index.html, style.css, sistemas.js, game.js) creada."

    # Instalaciones anteriores: el juego de un solo archivo pasa a su propia carpeta
    if [ -f "$WORKDIR/index.html" ]; then
        viejo="$WORKDIR/juego-anterior"
        n=2
        while [ -e "$viejo" ]; do viejo="$WORKDIR/juego-anterior-$n"; n=$((n + 1)); done
        { mkdir -p "$viejo" && mv "$WORKDIR/index.html" "$viejo/" && cp "$plantilla/.gitignore" "$viejo/"; } \
            || die "No se pudo mover el index.html anterior a $viejo"
        git_juego "$viejo"
        warn "Tu juego anterior (index.html suelto) se movio a $viejo. Se sigue abriendo desde el lanzador."
    fi

    if [ -d "$primero" ]; then
        info "mi-primer-juego ya existe: se conserva tal cual."
    else
        { mkdir -p "$primero" && cp -R "$plantilla/." "$primero/"; } || die "No se pudo crear $primero"
        ok "mi-primer-juego/ creado desde la plantilla."
    fi
    git_juego "$primero"

    [ "$usar_git" = "true" ] || info "Git no esta instalado: Aider se configura con git: false (funciona igual)."
}

# ---------------------------------------------------------------------
#  Paso 8: Python y Aider
# ---------------------------------------------------------------------
python_compatible() {  # Aider requiere Python 3.10 - 3.12
    "$1" -c 'import sys; sys.exit(0 if (3, 10) <= sys.version_info[:2] <= (3, 12) else 1)' >/dev/null 2>&1
}

buscar_python() {
    local c
    PY=""
    for c in python3.12 python3.11 python3.10 python3 python; do
        if tiene "$c" && python_compatible "$c"; then
            PY="$(command -v "$c")"
            return 0
        fi
    done
    return 1
}

instalar_uv() {
    if tiene uv; then UV="$(command -v uv)"; return 0; fi
    for UV in "$HOME/.local/bin/uv" "$HOME/.cargo/bin/uv"; do [ -x "$UV" ] && return 0; done
    info "Instalando uv (gestor de Python de Astral) en ~/.local/bin..."
    local tmp
    tmp="$(mktemp -d)"
    if descargar "https://astral.sh/uv/install.sh" "$tmp/uv.sh"; then
        UV_NO_MODIFY_PATH=1 sh "$tmp/uv.sh" >>"$LOG" 2>&1 || true
    fi
    rm -rf "$tmp"
    for UV in "$HOME/.local/bin/uv" "$HOME/.cargo/bin/uv"; do [ -x "$UV" ] && return 0; done
    UV=""
    return 1
}

instalar_aider_con_uv() {
    local venv="$1"
    info "Plan B: usar 'uv' para crear un venv con Python 3.12 descargado automaticamente."
    instalar_uv || { warn "No se pudo instalar uv."; return 1; }
    ok "uv disponible: $UV"
    rm -rf "$venv"
    "$UV" venv --seed --python 3.12 "$venv" || { warn "uv venv fallo."; return 1; }
    "$UV" pip install --python "$venv/bin/python" aider-chat || { warn "uv pip install aider-chat fallo."; return 1; }
    [ -x "$venv/bin/aider" ]
}

instalar_aider() {
    local venv="$WORKDIR/.venv" listo=0 i mm

    if [ -x "$venv/bin/aider" ] && "$venv/bin/aider" --version >/dev/null 2>&1; then
        ok "Aider ya estaba instalado en el venv ($("$venv/bin/aider" --version 2>/dev/null))."
        return 0
    fi
    [ -d "$venv" ] && { warn "Se encontro un .venv incompleto o danado; se vuelve a crear."; rm -rf "$venv"; }

    if buscar_python; then
        ok "Python compatible: $PY ($("$PY" -V 2>&1))"
        if "$PY" -m pip --version >/dev/null 2>&1; then
            ok "pip disponible en el Python base."
        else
            warn "pip no esta en el Python base; el venv lo incorpora con ensurepip."
        fi

        info "Creando entorno virtual: $venv"
        if ! "$PY" -m venv "$venv" >>"$LOG" 2>&1; then
            rm -rf "$venv"
            if [ "$PM" = "apt" ]; then
                mm="$("$PY" -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
                warn "Falta el modulo venv; se instala python${mm}-venv."
                instalar_paquetes "python${mm}-venv" || instalar_paquetes python3-venv || true
                "$PY" -m venv "$venv" >>"$LOG" 2>&1 || rm -rf "$venv"
            fi
        fi

        if [ -x "$venv/bin/python" ]; then
            ok "Entorno virtual creado."
            "$venv/bin/python" -m pip install --upgrade --disable-pip-version-check pip >>"$LOG" 2>&1 || true
            for i in 1 2; do
                info "Instalando aider-chat en el venv (intento $i/2, puede tardar varios minutos)..."
                if "$venv/bin/python" -m pip install --upgrade --disable-pip-version-check aider-chat; then
                    [ -x "$venv/bin/aider" ] && { listo=1; break; }
                fi
                warn "pip install aider-chat fallo."
            done
        else
            warn "No se pudo crear el entorno virtual con $PY."
        fi
    else
        warn "No hay Python 3.10 - 3.12 en el sistema (requerido por Aider)."
    fi

    if [ "$listo" -eq 0 ]; then
        instalar_aider_con_uv "$venv" && listo=1
    fi
    [ "$listo" -eq 1 ] || return 1

    if ! "$venv/bin/aider" --version >/dev/null 2>&1; then
        err "Aider se instalo pero no arranca (aider --version fallo)."
        return 1
    fi
    ok "Aider instalado en el venv: $("$venv/bin/aider" --version 2>/dev/null)"
}

# ---------------------------------------------------------------------
#  Resumen final
# ---------------------------------------------------------------------
mostrar_resumen() {
    local nombre_perfil="$PERFIL_1_NOMBRE"
    [ "$PERFIL" = "2" ] && nombre_perfil="$PERFIL_2_NOMBRE"
    printf '\n%s' "$C_OK"
    echo "  =============================================================="
    echo "     INSTALACION COMPLETA"
    echo "  =============================================================="
    printf '%s\n' "$C_RST"
    printf '  %sPerfil:%s        %s\n' "$C_BOLD" "$C_RST" "$nombre_perfil"
    printf '  %sModelo base:%s   %s  ->  coder-html (contexto 16K, temp 0.2)\n' "$C_BOLD" "$C_RST" "$MODELO_BASE"
    printf '  %sCarpeta:%s       %s%s%s\n' "$C_BOLD" "$C_RST" "$C_WARN" "$WORKDIR" "$C_RST"
    printf '  %sPrimer juego:%s  %s/mi-primer-juego\n' "$C_BOLD" "$C_RST" "$WORKDIR"
    printf '  %sLanzador:%s      %s/iniciar_agente.sh\n' "$C_BOLD" "$C_RST" "$WORKDIR"
    printf '  %sLog:%s           %s\n' "$C_BOLD" "$C_RST" "$LOG"
    echo
    printf '  %sCOMO USARLO%s\n' "$C_INFO" "$C_RST"
    echo "   1. Ejecuta:  $WORKDIR/iniciar_agente.sh"
    echo "   2. Elegi un juego de la lista (ENTER = el primero) o escribi el nombre de uno nuevo."
    echo "   3. Se abre el juego en el navegador y Aider: pega la Capa 1 de abajo."
    echo "   4. Recarga el navegador (F5), revisa el checklist de la IA y segui con las capas 2 a 7"
    echo "      (estan en PROMPTS_SUGERIDOS.txt). Si la IA se pone lenta, escribi /clear en Aider."
    echo
    printf '  %sCAPA 1 (copiala y pegala dentro de Aider):%s\n' "$C_INFO" "$C_RST"
    printf '  %s--------------------------------------------------------------%s\n' "$C_DIM" "$C_RST"
    printf '  %s%s%s\n' "$C_WARN" 'Implementa initGame() y updatePlayer() en game.js usando Input.keys. Dibuja la nave del jugador como un triangulo cian abajo y haz que se mueva izquierda/derecha sin salirse de CONFIG.width.' "$C_RST"
    printf '  %s--------------------------------------------------------------%s\n' "$C_DIM" "$C_RST"
    echo
    info "Las variables de entorno quedan activas en terminales nuevas (o tras 'source ~/.bashrc')."
}

# ---------------------------------------------------------------------
#  Programa principal
# ---------------------------------------------------------------------
main() {
    parsear_argumentos "$@"
    : >"$LOG" 2>/dev/null || LOG="/dev/null"
    banner

    [ "$(uname -s)" = "Linux" ] || die "Este instalador es para Linux. En Windows usa instalar_agente.ps1"

    # 1. Hardware, perfil, destino y dependencias
    paso 1 "Deteccion de hardware y perfil"
    detectar_ram
    elegir_perfil
    elegir_destino
    comprobar_disco
    preparar_sudo
    detectar_gestor
    instalar_dependencias_base

    # 2. Variables de entorno (antes de iniciar el servicio)
    paso 2 "Variables de entorno de Ollama"
    configurar_variables

    # 3. Ollama
    paso 3 "Instalacion de Ollama"
    instalar_ollama

    # 4. Servicio + healthcheck
    paso 4 "Inicio del servicio Ollama"
    iniciar_ollama

    # 5. Modelo base con fallback
    paso 5 "Descarga del modelo (con fallback automatico)"
    local cadena=() m
    if [ "$PERFIL" = "1" ]; then cadena=("${PERFIL_1_MODELOS[@]}"); else cadena=("${PERFIL_2_MODELOS[@]}"); fi
    if [ -n "$MODELO" ]; then
        info "Modelo pedido por parametro: $MODELO (se prueba primero)"
        local resto=()
        for m in "${cadena[@]}"; do [ "$m" = "$MODELO" ] || resto+=("$m"); done
        cadena=("$MODELO" "${resto[@]}")
    fi
    descargar_modelo_con_fallback "${cadena[@]}" || die "No se pudo descargar ningun modelo de la cadena. Revisa la conexion y el espacio en disco."

    # 6. Modelo custom
    paso 6 "Creacion del modelo custom '$MODELO_CUSTOM' (contexto 16K)"
    crear_modelo_custom
    probar_modelo_custom

    # 7. Carpeta de trabajo
    paso 7 "Carpeta de trabajo y archivos del agente"
    crear_archivos_proyecto

    # 8. Python + Aider
    paso 8 "Python y Aider (entorno virtual dedicado)"
    instalar_aider || die "No se pudo instalar Aider. Instala Python 3.12 y volve a ejecutar este script."

    mostrar_resumen
}

# Permite hacer "source instalar_agente.sh" para probar funciones sin ejecutar la instalacion.
# Con "curl ... | bash" BASH_SOURCE esta vacio: en ese caso tambien se instala.
if [ -z "${BASH_SOURCE[0]:-}" ] || [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main "$@"
fi
