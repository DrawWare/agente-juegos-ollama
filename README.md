# Agente de Juegos IA 100% offline (Ollama + Aider)

Instaladores autónomos que dejan listo un agente de IA local capaz de programar juegos completos en un solo
`index.html` (hasta ~1000 líneas), pensado para PCs **sin GPU con 8 GB de RAM** (y un perfil para 16 GB).

| Script | Sistema |
|---|---|
| [instalar_agente.ps1](instalar_agente.ps1) | Windows 10/11 (PowerShell 5.1+) |
| [instalar_agente.sh](instalar_agente.sh) | Linux: Ubuntu/Debian, Arch, Fedora (openSUSE best-effort) |

## Uso

**Windows** (PowerShell, sin permisos de administrador):

```powershell
powershell -ExecutionPolicy Bypass -File .\instalar_agente.ps1
# sin preguntas:
powershell -ExecutionPolicy Bypass -File .\instalar_agente.ps1 -Perfil 1 -NoInteractivo
```

**Linux** (como usuario normal, el script pide `sudo` cuando lo necesita):

```bash
bash instalar_agente.sh
# sin preguntas:
bash instalar_agente.sh --perfil 1 --si
```

## Qué hace

1. Detecta la RAM y ofrece dos perfiles:
   - `[1] 8 GB (solo CPU)`: `qwen3.5:4b` → fallback `phi4-mini:3.8b` → `qwen2.5-coder:3b`
   - `[2] 16 GB`: `qwen2.5-coder:7b` → fallback `qwen3.5:9b` (y como último recurso la cadena del perfil 1)
2. Configura de forma permanente `OLLAMA_KV_CACHE_TYPE=q8_0`, `OLLAMA_FLASH_ATTENTION=1` y
   `OLLAMA_MAX_LOADED_MODELS=1` (variables de usuario en Windows; `~/.profile`, `~/.bashrc`,
   `environment.d` y un drop-in de systemd en Linux) **antes** de iniciar Ollama.
3. Instala Ollama si falta (winget o instalador oficial / `install.sh` oficial) y espera a que
   `http://localhost:11434` responda.
4. Descarga el modelo con fallback y crea `coder-html` desde un `Modelfile` temporal
   (`num_ctx 16384`, `temperature 0.2`), que luego borra.
5. Crea la carpeta de trabajo (`~/AgenteJuegos` o en el Escritorio) con:
   - `.aider.conf.yml` (`ollama_chat/coder-html`, `edit-format: diff`, `auto-commits: false`, `map-tokens: 512`)
   - `REGLAS_JUEGO.md` (reglas: un solo `index.html`, Canvas/SVG, Web Audio procedural, 4 fases con diffs)
   - `index.html` (plantilla: canvas negro centrado + bucle `requestAnimationFrame`)
   - `INICIAR_AGENTE.bat` / `iniciar_agente.sh` (lanzador de 1 clic)
   - Extras: `.aider.model.settings.yml` y `.aider.model.metadata.json` (fijan el contexto de 16K en
     Aider, que si no lo recalcula por su cuenta), `PROMPTS_SUGERIDOS.txt` y `.gitignore`.
6. Instala Aider en un `.venv` dentro de esa carpeta (Aider requiere Python 3.10–3.12; si no hay uno
   compatible, instala Python 3.12 con winget o usa `uv` para descargarlo).
7. Prueba que el modelo cargue y muestra un resumen con el primer prompt para pegar en Aider.

Los scripts son idempotentes: se pueden volver a ejecutar sin perder el `index.html` existente (los demás
archivos que cambian se respaldan como `.bak`).

---

# Guía alternativa: asistente de código en VS Code con Continue

Este entorno replica, de forma **100% local y gratuita**, gran parte de lo que hace Claude Code dentro de VS Code:
chat con el código, autocompletado, edición inline y un modo "agente" que puede ejecutar comandos de terminal y
crear/editar archivos por su cuenta.

La configuración final usa **dos modelos** (más abajo se explica por qué, con datos medidos en esta máquina):

- **`qwen2.5-coder:3b`** para chat, autocompletado y edición — el que mejor calidad de código da en este hardware.
- **`llama3.2:3b`** para el **modo Agente** — es el modelo que, de 10 probados, resultó ser el único liviano
  (3B) con tool-calling realmente confiable en esta versión de Ollama (sección 6).

Ya quedó instalado y configurado en esta máquina. Esta guía es para repetir el proceso en otra PC, en ~20-25
minutos (la mayor parte es la descarga de los modelos).

---

## 1. Qué vas a instalar

| Componente | Rol |
|---|---|
| [Ollama](https://ollama.com) | Motor que corre el modelo LLM localmente y expone una API en `http://localhost:11434` |
| Modelo `qwen2.5-coder` | Modelo especializado en código, para chat/autocompletado/edición (elegís el tamaño según el hardware, ver sección 3) |
| Modelo `llama3.2:3b` | Modelo liviano con tool-calling confiable, usado específicamente para el modo Agente (ver sección 6) |
| Extensión **Continue** (`continue.continue`) en VS Code | Interfaz de chat/autocompletado/edición/agente dentro del editor, apuntando a Ollama en vez de a la nube |

Nada de esto envía código a internet: todo corre en la propia máquina.

---

## 2. Instalar Ollama

### Windows

```powershell
winget install --id Ollama.Ollama -e
```

(o descargar el instalador manualmente desde https://ollama.com/download/windows)

Verificar:

```powershell
ollama --version
```

Si `ollama` no se reconoce como comando justo después de instalar, cerrá y volvé a abrir la terminal (el
instalador agrega la carpeta al PATH, pero la sesión actual no lo recarga sola).

Ollama se instala con una app en bandeja del sistema que arranca sola con Windows y mantiene el servidor
corriendo en segundo plano. Si no ves el ícono de llama en la bandeja, abrila una vez desde el menú Inicio
("Ollama") o corré manualmente:

```powershell
ollama serve
```

### macOS

```bash
brew install ollama
```

(o el instalador `.dmg` desde el sitio oficial). En Mac, Ollama corre como app de bandeja igual que en Windows.

### Linux

```bash
curl -fsSL https://ollama.com/install.sh | sh
```

Esto instala Ollama como servicio de systemd (`systemctl status ollama` para verificar).

---

## 3. Elegir el tamaño del modelo según el hardware

`qwen2.5-coder` viene en varios tamaños. Cuanto más grande, mejor calidad de código y más confiable es el
"tool calling" (necesario para el modo agente) — pero más RAM/CPU/GPU necesita y más lento responde.

| Modelo | Descarga | RAM recomendada | Cuándo usarlo |
|---|---|---|---|
| `qwen2.5-coder:0.5b` | ~0.4 GB | 4 GB | Netbooks muy limitadas, solo autocompletado básico |
| `qwen2.5-coder:1.5b` | ~1 GB | 4-8 GB | Laptops modestas, respuestas muy rápidas, calidad limitada |
| **`qwen2.5-coder:3b`** | **~1.9 GB** | **8 GB** | **Elegido en esta máquina** (i5-7200U, 8 GB RAM, sin GPU dedicada) — el mejor balance calidad/velocidad en CPU |
| `qwen2.5-coder:7b` | ~4.7 GB | 16 GB (o GPU con 8 GB VRAM) | Mejor calidad de código, pero probado en esta notebook: **no resultó más confiable para tool-calling/Agente** que el 3b (ver sección 6), y ~8x más lento sin GPU. Solo vale la pena con GPU o para chat de mayor calidad, no como solución al modo Agente |
| `qwen2.5-coder:14b` | ~9 GB | 16-32 GB o GPU con 12+ GB VRAM | Equipos de escritorio potentes |
| `qwen2.5-coder:32b` | ~20 GB | GPU con 24 GB VRAM para velocidad usable | Workstations con GPU dedicada grande |

Regla práctica: el tamaño del modelo (en GB) no debería superar ~40-50% de la RAM total disponible, si vas a
usar la compu para otras cosas (VS Code, navegador, etc.) al mismo tiempo.

En una PC con GPU NVIDIA (o Apple Silicon), Ollama usa la GPU automáticamente y podés subir uno o dos escalones
en la tabla sin perder velocidad.

Descargar el modelo elegido:

```powershell
ollama pull qwen2.5-coder:3b
```

Verificar que quedó disponible:

```powershell
ollama list
```

Probar que responde bien (opcional):

```powershell
ollama run qwen2.5-coder:3b "Escribí una función en Python que devuelva el n-ésimo número de Fibonacci"
```

---

## 4. Instalar la extensión Continue en VS Code

Con VS Code instalado y el comando `code` disponible en el PATH:

```powershell
code --install-extension Continue.continue
```

O buscar **"Continue"** (autor: `Continue`) en el panel de Extensiones de VS Code e instalar desde ahí.

---

## 5. Configurar Continue para usar Ollama

Continue guarda su configuración en `~/.continue/config.yaml` (en Windows:
`C:\Users\<usuario>\.continue\config.yaml`). Se crea solo la primera vez que abrís VS Code con la extensión
instalada; si no existe todavía, abrí VS Code una vez y luego cerralo.

Reemplazá el contenido de ese archivo por esto (ajustando el nombre del modelo si elegiste otro tamaño en el
paso 3):

```yaml
name: Local Assistant
version: 1.0.0
schema: v1

models:
  - name: Qwen2.5 Coder 3B (rapido, uso diario)
    provider: ollama
    model: qwen2.5-coder:3b
    apiBase: http://localhost:11434
    roles:
      - chat
      - edit
      - apply
      - autocomplete
    capabilities:
      - tool_use
    defaultCompletionOptions:
      contextLength: 8192
      temperature: 0.2

  - name: Qwen2.5 Coder 7B (mas lento, no mejora el agente)
    provider: ollama
    model: qwen2.5-coder:7b
    apiBase: http://localhost:11434
    roles:
      - chat
      - edit
      - apply
    capabilities:
      - tool_use
    defaultCompletionOptions:
      contextLength: 8192
      temperature: 0.2

  - name: Llama 3.2 3B (usar para modo Agente)
    provider: ollama
    model: llama3.2:3b
    apiBase: http://localhost:11434
    roles:
      - chat
      - edit
      - apply
    capabilities:
      - tool_use
    defaultCompletionOptions:
      contextLength: 8192
      temperature: 0.2
```

`qwen2.5-coder:7b` es opcional (ver sección 6 por qué no soluciona nada del modo Agente); si te falta espacio en
disco lo podés omitir sin perder funcionalidad.

Guardá el archivo. Continue detecta el cambio solo, no hace falta reiniciar VS Code (si no lo toma, sí conviene
reiniciar la ventana con `Developer: Reload Window` desde la paleta de comandos).

Con varios modelos en la lista, en el panel de chat de Continue aparece un selector para elegir con cuál hablar
en cada momento: dejá **Qwen2.5 Coder 3B** como default para el día a día (chat/autocompletado/edición), y
cambiá manualmente a **Llama 3.2 3B** en el selector cuando vayas a usar el **modo Agente** (sección 6) — ese
cambio de modelo sí importa, y mucho.

---

## 6. Usarlo en VS Code

Con Ollama corriendo en segundo plano (ícono en la bandeja, o `ollama serve` en una terminal):

- **Chat**: `Ctrl+L` (Windows/Linux) o `Cmd+L` (Mac) abre el panel de chat de Continue.
- **Edición inline**: seleccioná código y `Ctrl+I` / `Cmd+I` para pedirle que lo modifique en el lugar.
- **Autocompletado**: sugerencias tipo "ghost text" mientras escribís, automáticas.
- **Modo Agente**: en el panel de chat de Continue hay un selector de modo (Chat / Agent). En modo Agente,
  el modelo puede proponer y ejecutar comandos de terminal, crear y editar archivos, buscar en el repo, etc. —
  de forma similar a Claude Code, pero pidiendo tu aprobación en cada paso (podés configurar qué acciones se
  auto-aprueban desde la configuración de Continue).

### ⚠️ El tool-calling (modo Agente) depende mucho más de LA FAMILIA del modelo que de su tamaño

Al principio probé `qwen2.5-coder:3b` y `qwen2.5-coder:7b` — los dos fallaron igual: cuando le pedía crear un
archivo con una herramienta `create_new_file`, devolvían la llamada como **texto JSON suelto** dentro de la
respuesta, no como una function-call nativa (`tool_calls` vacío). Resultado en Continue: el botón "Apply" tira
`Could not resolve filepath to apply changes` porque no hay una tool-call real que resolver. Subir de 3B a 7B
no cambió nada, solo lo hizo ~8x más lento.

Eso llevó a la pregunta correcta: ¿es un problema de tamaño, o de qué modelo específicamente? Así que bajé,
probé (crear archivo + usar la terminal, contra la API cruda de Ollama, chequeando si `message.tool_calls`
viene poblado de verdad) y borré, uno por uno, **10 modelos livianos y gratuitos** conocidos por su soporte de
tool-calling:

| Modelo | Crear archivo | Usar terminal | Velocidad (tok/s) | Tamaño |
|---|---|---|---|---|
| **`llama3.2:3b`** | ✅ | ✅ | ~10-11 | 2 GB |
| `llama3.1:8b` | ✅ | ✅ | ~4 (lento sin GPU) | 4.9 GB |
| `qwen3:8b` | ✅ | ✅ | ~3.5, pero 166-247s por respuesta (modo "thinking" sin desactivar) | 5.2 GB |
| `qwen3:1.7b` | ❌ | ✅ | ~15 | 1.4 GB |
| `qwen3:4b` | ⚠️ timeout | ✅ | lento (thinking) | 2.6 GB |
| `mistral:7b` | ❌ | ✅ | ~5 | 4.1 GB |
| `hermes3:8b` | ❌ | ✅ | ~4 | 4.9 GB |
| `granite3.1-dense:2b` | ❌ | ❌ | ~13 | 1.6 GB |
| `granite3.1-dense:8b` | ❌ | ❌ | ~3-4 | 4.9 GB |
| `hermes3:3b` | ❌ | ❌ | ~9 | 2 GB |

**Ganador claro: `llama3.2:3b`** — el único modelo liviano (3B) con tool-calling nativo confiable en las dos
pruebas, y además el más rápido del grupo en esta notebook sin GPU. `llama3.1:8b` y `qwen3:8b` también
funcionan correctamente, pero son 4-8x más lentos sin GPU (qwen3:8b en particular tarda varios minutos por
respuesta porque su modo de "razonamiento" interno no estaba desactivado en la prueba — con `"think": false`
en la request probablemente sería mucho más rápido, quedó como posible mejora a probar más adelante).

Nota curiosa: modelos como Granite 3.1 y Hermes 3 son conocidos justamente por su entrenamiento en tool-use, y
sin embargo fallaron acá — devuelven la llamada envuelta en tags `<tool_call>...</tool_call>` (el formato
"correcto" de su entrenamiento) pero esta versión de Ollama (0.32.9) no la extrae a `tool_calls` para esos
templates en particular. Es decir, la falla no es "el modelo no sabe usar herramientas", es "esta versión de
Ollama no sabe interpretar el formato de salida de este modelo puntual". Con Llama 3.2/3.1 sí lo interpreta
bien, probablemente porque fue la familia de referencia con la que Ollama implementó tool-calling originalmente.

**Configuración final que quedó funcionando:**

- **`qwen2.5-coder:3b`**: chat, autocompletado y edición del día a día (mejor calidad de código, rápido).
- **`llama3.2:3b`**: elegido como modelo en el selector de Continue específicamente para el **modo Agente**
  (crear archivos, correr comandos). Es liviano (2 GB) y rápido en esta notebook.

En la práctica: para el 90% del trabajo (chat, autocompletado, editar código existente) usá el modelo Qwen. Para
"creame este archivo" / "corré este comando", cambiá al modelo Llama 3.2 en el selector del panel de chat de
Continue y usá el modo Agente — ahora sí debería aplicar los cambios correctamente en vez de tirar el error de
"Could not resolve filepath".

---

## 7. Problemas comunes

- **`ollama` no se reconoce como comando**: cerrar y reabrir la terminal (o la sesión de Windows) para que
  tome el PATH nuevo.
- **Continue dice que no puede conectar al modelo**: verificar que Ollama esté corriendo
  (`http://localhost:11434` debe responder — abrilo en el navegador, tiene que decir "Ollama is running").
  Si no, abrir la app "Ollama" desde el menú Inicio, o correr `ollama serve` en una terminal.
- **Las respuestas son muy lentas**: es esperable sin GPU en equipos con pocos núcleos. Opciones: usar un
  modelo más chico (`1.5b`), cerrar otros programas pesados, o migrar a una PC con GPU/más RAM.
- **Puerto 11434 ocupado**: otra instancia de Ollama ya está corriendo; no hace falta lanzar una segunda.
- **Querés cambiar de modelo**: `ollama pull <modelo>` y actualizar el campo `model:` en `config.yaml`.
- **`ollama pull` falla con `Error: EOF` (típico si la descarga se corta a mitad de camino, por wifi
  inestable o por cortar el comando manualmente)**: Ollama guarda descargas parciales en
  `~/.ollama/models/blobs/` (archivos `sha256-...-partial` y `sha256-...-partial-N`) para poder resumir. Si
  uno de esos archivos queda corrupto (por ejemplo, truncado a 0 bytes por un corte abrupto), el resume falla
  en seco ni bien arranca. Solución: borrar todos los archivos de ese blob y volver a bajar limpio:
  ```powershell
  Remove-Item "$env:USERPROFILE\.ollama\models\blobs\sha256-<hash-que-aparece-en-el-error>*"
  ollama pull <modelo>
  ```
  (el hash se ve en el nombre de archivo listando esa carpeta; se puede borrar con confianza, se vuelve a
  descargar solo).

---

## 8. Desinstalar / limpiar

- Ollama: Panel de Windows "Aplicaciones instaladas" → Ollama → Desinstalar (o `winget uninstall Ollama.Ollama`).
- Modelos descargados: `ollama rm qwen2.5-coder:3b`, `ollama rm llama3.2:3b`, etc. (liberan varios GB de disco).
- Extensión Continue: desinstalar desde el panel de Extensiones de VS Code.
- Configuración: borrar la carpeta `~/.continue`.
