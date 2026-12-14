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

# Ajustes del modelo local (contexto fijo de 16K, sin costo por token)
model-settings-file: .aider.model.settings.yml
model-metadata-file: .aider.model.metadata.json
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
# REGLAS OBLIGATORIAS PARA PROGRAMAR EL JUEGO

Sos un programador experto en videojuegos HTML5. Cumplí TODAS estas reglas en CADA respuesta.

## 1. Un único archivo
- Todo el juego vive en `index.html`: HTML + CSS (`<style>`) + JavaScript (`<script>`) juntos.
- PROHIBIDO crear otros archivos (.js, .css, .json, imágenes, audio).
- PROHIBIDO usar librerías, frameworks, CDNs, `import`, `fetch`, fuentes web o cualquier recurso externo.
- El juego debe funcionar 100% offline abriendo `index.html` con doble clic.

## 2. Gráficos
- Dibujá todo con la API Canvas 2D (`fillRect`, `arc`, `beginPath`, `lineTo`, gradientes, `save/restore`) o SVG inline.
- Sin imágenes externas ni base64: los sprites se dibujan con código (formas geométricas o matrices de píxeles).
- Usá una paleta de colores coherente definida como constantes en la sección CONFIG.

## 3. Sonido
- Solo sonido procedural con la Web Audio API (`AudioContext`, `OscillatorNode`, `GainNode`, ruido con `AudioBuffer`).
- Creá o reanudá el `AudioContext` recién después de la primera interacción del usuario (tecla o clic).
- Sin archivos de audio de ningún tipo.

## 4. Construcción incremental en 4 fases
Trabajá SOLO en la fase que se te pida. No adelantes fases.
1. **Fase 1 – Base/Canvas:** estructura HTML, canvas, bucle `requestAnimationFrame` con delta time, estados del juego (título, jugando, pausa, game over) y dibujo del jugador.
2. **Fase 2 – Físicas/Controles:** entrada de teclado (y mouse/táctil si aplica), movimiento con `dt`, colisiones (AABB o círculos), límites de pantalla.
3. **Fase 3 – Enemigos/Niveles/UI:** enemigos con comportamiento, progresión de niveles o dificultad, puntaje, vidas, HUD, récord en `localStorage`.
4. **Fase 4 – Partículas/Sonido/Pulido:** sistema de partículas, efectos de sonido Web Audio, sacudida de cámara, transiciones y ajustes finales.

Al terminar cada fase el juego debe abrir y funcionar sin errores en la consola del navegador.

## 5. Cómo editar (MUY IMPORTANTE)
- Editá SIEMPRE con bloques SEARCH/REPLACE pequeños y precisos (formato diff).
- El texto de SEARCH debe ser una copia EXACTA de líneas que existen hoy en `index.html` (mismos espacios e indentación).
- NUNCA borres ni reescribas código existente que funciona, salvo que se pida explícitamente. Agregá código nuevo.
- NUNCA reemplaces el archivo completo, NUNCA uses `...` ni comentarios como `// resto del código igual`.
- Respetá las secciones marcadas `// ===== NOMBRE =====` (CONFIG, ESTADO, INPUT, UPDATE, RENDER, BUCLE PRINCIPAL).
  Podés crear secciones nuevas con el mismo formato (por ejemplo `// ===== ENEMIGOS =====`).
- Si un cambio es grande, dividilo en varios bloques SEARCH/REPLACE chicos.

## 6. Calidad del código
- JavaScript moderno (ES2020) con `'use strict'`, `const`/`let`, nada de `var`.
- Todo movimiento y temporizador usa `dt` (delta time en segundos). Un solo bucle `requestAnimationFrame`.
- El estado del juego vive en objetos/arrays dentro de la sección ESTADO, no en variables sueltas.
- Funciones cortas y reutilizables, comentarios breves en español.
- Límite total aproximado: 1000 líneas. Código compacto, sin duplicación.

## 7. Formato de las respuestas
- Respondé en español.
- Antes de los bloques de edición, explicá en máximo 3 líneas qué vas a cambiar.
- No pidas permiso ni hagas preguntas si la consigna es clara: implementá directamente.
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
EOF
}

contenido_lanzador() {
    cat <<'EOF'
#!/usr/bin/env bash
# Lanzador del Agente de Juegos IA (Aider + Ollama). Generado por instalar_agente.sh
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR" || exit 1

export OLLAMA_KV_CACHE_TYPE=q8_0
export OLLAMA_FLASH_ATTENTION=1
export OLLAMA_MAX_LOADED_MODELS=1
export OLLAMA_API_BASE="http://127.0.0.1:11434"

if [ -t 1 ]; then
    C_OK=$'\033[1;32m'; C_INFO=$'\033[1;36m'; C_ERR=$'\033[1;31m'; C_RST=$'\033[0m'
else
    C_OK=""; C_INFO=""; C_ERR=""; C_RST=""
fi
ok()   { printf '%s[OK]%s    %s\n'   "$C_OK"   "$C_RST" "$*"; }
info() { printf '%s[INFO]%s  %s\n'   "$C_INFO" "$C_RST" "$*"; }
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

# 4. Lanzar Aider
info "Abriendo Aider. Escribi /exit para salir."
info "Abri index.html en el navegador para ver el juego. Recarga con F5 tras cada cambio."
echo
exec aider --read REGLAS_JUEGO.md index.html "$@"
EOF
}

contenido_gitignore() {
    cat <<'EOF'
.venv/
.aider*
!.aider.conf.yml
!.aider.model.settings.yml
!.aider.model.metadata.json
*.bak
EOF
}

contenido_prompts() {
    cat <<'EOF'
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
EOF
}

crear_archivos_proyecto() {
    mkdir -p "$WORKDIR" || die "No se pudo crear la carpeta $WORKDIR"
    ok "Carpeta de trabajo: $WORKDIR"

    local usar_git="false"
    tiene git && usar_git="true"

    contenido_aider_conf "$usar_git" | escribir_archivo "$WORKDIR/.aider.conf.yml"            || die "Error escribiendo .aider.conf.yml"
    contenido_model_settings         | escribir_archivo "$WORKDIR/.aider.model.settings.yml"  || die "Error escribiendo .aider.model.settings.yml"
    contenido_model_metadata         | escribir_archivo "$WORKDIR/.aider.model.metadata.json" || die "Error escribiendo .aider.model.metadata.json"
    ok ".aider.conf.yml (+ ajustes de modelo) creado."

    contenido_reglas | escribir_archivo "$WORKDIR/REGLAS_JUEGO.md" || die "Error escribiendo REGLAS_JUEGO.md"
    ok "REGLAS_JUEGO.md creado."

    if [ -f "$WORKDIR/index.html" ]; then
        warn "index.html ya existe: se conserva tu juego actual (no se sobrescribe)."
    else
        contenido_index | escribir_archivo "$WORKDIR/index.html" || die "Error escribiendo index.html"
        ok "index.html (plantilla con canvas y requestAnimationFrame) creado."
    fi

    contenido_lanzador | escribir_archivo "$WORKDIR/iniciar_agente.sh" || die "Error escribiendo iniciar_agente.sh"
    chmod +x "$WORKDIR/iniciar_agente.sh" || die "No se pudo dar permiso de ejecucion a iniciar_agente.sh"
    ok "iniciar_agente.sh creado (ejecutable)."

    contenido_prompts   | escribir_archivo "$WORKDIR/PROMPTS_SUGERIDOS.txt" || warn "No se pudo escribir PROMPTS_SUGERIDOS.txt"
    contenido_gitignore | escribir_archivo "$WORKDIR/.gitignore"            || warn "No se pudo escribir .gitignore"

    if [ "$usar_git" = "true" ]; then
        if [ ! -d "$WORKDIR/.git" ]; then
            if git -C "$WORKDIR" init -q >>"$LOG" 2>&1; then
                ok "Repositorio git local inicializado (Aider lo usa para el mapa del codigo)."
            else
                warn "No se pudo inicializar git; Aider funcionara igual."
            fi
        fi
    else
        info "Git no esta instalado: Aider se configura con git: false (funciona igual)."
    fi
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
    printf '  %sLanzador:%s      %s/iniciar_agente.sh\n' "$C_BOLD" "$C_RST" "$WORKDIR"
    printf '  %sLog:%s           %s\n' "$C_BOLD" "$C_RST" "$LOG"
    echo
    printf '  %sCOMO USARLO%s\n' "$C_INFO" "$C_RST"
    echo "   1. Ejecuta:  $WORKDIR/iniciar_agente.sh"
    echo "   2. Cuando aparezca el prompt de Aider, pega el primer prompt de abajo."
    echo "   3. Abri index.html en el navegador y recarga (F5) tras cada cambio."
    echo "   4. Segui con las fases 2, 3 y 4 (estan en PROMPTS_SUGERIDOS.txt)."
    echo
    printf '  %sPRIMER PROMPT (copialo y pegalo dentro de Aider):%s\n' "$C_INFO" "$C_RST"
    printf '  %s--------------------------------------------------------------%s\n' "$C_DIM" "$C_RST"
    printf '  %sFase 1 de REGLAS_JUEGO.md: converti index.html en la base de un juego arcade de naves llamado "Astro Defensa". Fondo de estrellas animado en varias capas, nave del jugador dibujada con Canvas en la parte inferior, pantalla de titulo con "Presiona ENTER para empezar" y estados del juego (titulo, jugando, pausa con P, game over). Solo la fase 1.%s\n' "$C_WARN" "$C_RST"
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
