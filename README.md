# Agente de Juegos IA 100% offline (Ollama + Aider)

> 👉 **[Ver Guía Visual Paso a Paso (Súper Fácil)](https://drawware.github.io/agente-juegos-ollama/)**
> — instalación y primer juego explicados para que cualquiera, incluso un chico de 10 años, pueda seguirlos.

Un "programador de juegos" con inteligencia artificial que corre **en tu propia PC, gratis y sin internet**
(después de instalarlo). Le pedís en español qué juego querés y lo va escribiendo, una capa por vez. Cada
juego vive en su propia carpeta y se abre con doble clic en el navegador. Está pensado para modelos chicos
(3B–4B) que corren en una PC común: el juego arranca de un esqueleto ya armado, con física, sonido y teclado
listos para usar, y se completa en 7 pasos cortos que se prueban uno por uno.

Por dentro usa [Ollama](https://ollama.com) (corre el modelo de IA localmente) y [Aider](https://aider.chat)
(el agente que edita el código).

## Requisitos mínimos

| | |
|---|---|
| **Sistema** | Windows 10/11, o Linux (Ubuntu/Debian, Arch, Fedora y derivadas) |
| **RAM** | 8 GB (con 16 GB podés usar un modelo más grande y mejor) |
| **GPU** | No hace falta: funciona solo con el procesador |
| **Disco** | ~12 GB libres |
| **Internet** | Solo durante la instalación (descarga ~2-5 GB) |

No hace falta ser administrador: el instalador pide permisos solo cuando los necesita.

## 1. Instalación en un solo comando

### Windows

1. Abrí **PowerShell**: tecla Windows, escribí `PowerShell` y Enter (no hace falta "Ejecutar como
   administrador").
2. Copiá y pegá esta línea, y apretá Enter:

```powershell
irm https://raw.githubusercontent.com/DrawWare/agente-juegos-ollama/main/instalar_agente.ps1 | iex
```

### Linux

Abrí una terminal, pegá esta línea y apretá Enter (te va a pedir tu contraseña para instalar paquetes):

```bash
curl -fsSL https://raw.githubusercontent.com/DrawWare/agente-juegos-ollama/main/instalar_agente.sh | bash
```

### Qué te va a preguntar

- **Perfil**: `[1]` para PCs de 8 GB, `[2]` para 16 GB. Ya te sugiere el correcto según tu RAM: con Enter
  aceptás la sugerencia.
- **Carpeta**: dónde guardar tus juegos. Por defecto `AgenteJuegos` dentro de tu carpeta de usuario (Enter).

Después instala todo solo. La primera vez tarda entre 10 y 30 minutos, según tu conexión (lo más pesado es
bajar el modelo). Al final muestra **INSTALACION COMPLETA** y la Capa 1 para copiar.

## 2. Abrir el agente y elegir el juego

| Sistema | Cómo abrirlo |
|---|---|
| Windows | Doble clic en **"Agente de Juegos IA"** en el Escritorio (o en `INICIAR_AGENTE.bat`, dentro de la carpeta `AgenteJuegos`) |
| Linux | En una terminal: `~/AgenteJuegos/iniciar_agente.sh` |

El lanzador arranca Ollama si no estaba corriendo y muestra tus juegos:

```
  TUS JUEGOS (carpetas dentro de AgenteJuegos)
    [1] astro-defensa
    [2] mi-primer-juego

  Numero o nombre (ENTER = 1):
```

- Escribí el **número** de un juego para seguir editándolo (con Enter, el primero de la lista).
- O escribí el **nombre** de un juego nuevo, por ejemplo `gato-saltarin`. Se crea su carpeta con los archivos
  base ya listos. Usá letras sin acentos, números y guiones (los espacios se cambian por guiones solos).

Después abre el juego en el navegador y deja a Aider esperando tus instrucciones (un `>` para escribir). Para
salir, escribí `/exit`. La primera vez ya tenés `mi-primer-juego`: una pantalla oscura que dice "Plantilla
lista: pedile la Capa 1 a Aider".

> **Tip:** si la IA se vuelve lenta o pierde el hilo tras muchos turnos, escribí `/clear` dentro de Aider.
> Limpia el historial del chat **sin tocar tu código**, y la IA retoma desde la línea `// ESTADO ACTUAL:` de
> `game.js`. Es la forma más simple de mantener la velocidad en una PC de 8 GB.

## 3. Cómo se organiza cada juego

```
AgenteJuegos/
├── INICIAR_AGENTE.bat      (iniciar_agente.sh en Linux)
├── REGLAS_JUEGO.md         las 8 reglas de hierro que Aider lee en cada pedido
├── PROMPTS_SUGERIDOS.txt   las 7 capas listas para copiar
├── _plantilla/             archivos base de cada juego nuevo (no la toques)
├── mi-primer-juego/
│   ├── index.html          el canvas de 800x600 y la carga de los scripts
│   ├── style.css           fondo oscuro y canvas centrado
│   ├── sistemas.js         kit ya programado: teclado, colisiones, partículas y sonido
│   └── game.js             TU juego: CONFIG, estado y funciones esqueleto a completar
└── astro-defensa/          ...un juego por carpeta
```

Los scripts se cargan con etiquetas `<script src="...">` clásicas, en orden, **nunca** como módulos
(`type="module"`): así el juego funciona con doble clic sobre `index.html`, sin instalar ningún servidor.
Para compartir un juego, alcanza con mandar su carpeta.

## 4. La metodología: 7 capas sobre un esqueleto

Un modelo de 3B–4B que corre en CPU se traba, pierde el hilo o rompe el código si le pedís "haceme un juego
completo". Este agente le da tanto armado que solo le queda completar huecos chicos:

| Técnica | Qué hace |
|---|---|
| **Esqueleto primero** | `game.js` ya trae `gameLoop()` funcionando y funciones vacías (`initGame()`, `updatePlayer()`, `updateBullets()`, `updateEnemies()`, `checkCollisions()`, `drawHUD()`) marcadas con `/* TODO */`. Cada pedido completa una. |
| **Sistemas pre-armados** | `sistemas.js` trae `Input` (teclado), `collideAABB` (colisiones), `Particles` (explosiones) y `AudioFX` (sonidos sintetizados). El modelo los usa en lugar de reinventarlos. |
| **`CONFIG` centralizado** | Velocidades, vidas, colores y tiempos viven en un solo objeto: se ajusta el juego sin tocar la lógica. |
| **Presupuesto de contexto** | El lanzador abre solo `game.js` para editar; `index.html`, `sistemas.js` y las reglas van como referencia de solo lectura. |
| **Memoria en el archivo** | La línea 1 de `game.js` (`// ESTADO ACTUAL: ...`) resume qué ya funciona, para retomar después de un `/clear`. |
| **Test visual obligatorio** | Cada respuesta termina con *Qué deberías ver ahora* y un *Checklist de prueba* para comprobar en el navegador. |

Las 7 capas (los textos completos están en `PROMPTS_SUGERIDOS.txt`):

| Capa | Qué agrega | Función |
|---|---|---|
| **1. Jugador** | Nave triangular que se mueve sin salirse de la pantalla | `initGame()`, `updatePlayer()` |
| **2. Disparos** | Balas con `Space` y tiempo de recarga | `updateBullets()` |
| **3. Un enemigo** | Enemigos que bajan cada `CONFIG.spawnRate` frames | `updateEnemies()` |
| **4. Colisiones** | Explosiones, puntos y vidas, con `collideAABB`, `Particles` y `AudioFX` | `checkCollisions()` |
| **5. HUD y vidas** | Puntaje y vidas en pantalla | `drawHUD()` |
| **6. Estados** | Menú, partida y game over; empezar con Enter y reiniciar | `gameLoop()` + `state.screen` |
| **7. Pulido** | Sonido de disparo, estrellas de fondo y ajuste de `CONFIG` | varias |

Cómo trabajar cada capa:

1. Copiá la capa de `PROMPTS_SUGERIDOS.txt`, pegala en Aider y apretá Enter.
2. Esperá a que termine de escribir. En una PC sin GPU puede tardar varios minutos: es normal.
3. Recargá el juego en el navegador con **F5** y revisá el *Checklist de prueba* que te dio la IA.
4. Si algo no anda, decíselo a Aider con palabras simples ("la nave no se mueve con las flechas"). Si hay un
   error, apretá **F12** en el navegador, copiá el mensaje rojo de la pestaña *Consola* y pegáselo.
5. Recién cuando la capa funcione, pasá a la siguiente. Si la IA se pone lenta, `/clear`.

¿Querés otro juego? Abrí el lanzador, escribí un nombre nuevo (por ejemplo `gato-saltarin`) y usá las mismas 7
capas cambiando "nave", "disparos" y "enemigo" por tu idea. Si `game.js` pasa de ~180 líneas, la IA va a
proponer mover los enemigos a un `enemies.js`; para que pueda enlazarlo, escribí `/add index.html`.

## Opciones avanzadas

**Instalar sin preguntas** (perfil 1, carpeta por defecto):

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/DrawWare/agente-juegos-ollama/main/instalar_agente.ps1))) -Perfil 1 -NoInteractivo
```

```bash
curl -fsSL https://raw.githubusercontent.com/DrawWare/agente-juegos-ollama/main/instalar_agente.sh | bash -s -- --perfil 1 --si
```

**Elegir el modelo.** En el perfil de 8 GB el modelo por defecto es `qwen2.5-coder:3b`: responde directo, sin
"pensar" antes, y es el más ágil en CPU. `qwen3.5:4b` escribe mejor código pero antes de responder genera un
bloque de razonamiento (`<think>`) que en una PC sin GPU puede demorar varios minutos. Para usarlo igual, agregá
`-Modelo qwen3.5:4b` (Windows) o `--modelo qwen3.5:4b` (Linux) a los comandos de arriba. Sirve cualquier
modelo de [ollama.com/library](https://ollama.com/library); si falla la descarga, el instalador sigue con la
cadena del perfil.

**Ejecutar los scripts descargados** (en lugar del comando de una línea):

```powershell
powershell -ExecutionPolicy Bypass -File .\instalar_agente.ps1 [-Perfil 1|2] [-Destino C:\ruta] [-Modelo nombre] [-NoInteractivo]
```

```bash
bash instalar_agente.sh [--perfil 1|2] [--destino ~/ruta] [--modelo nombre] [--si]
```

## Qué hace el instalador

1. Detecta la RAM y ofrece dos perfiles:
   - `[1] 8 GB (solo CPU)`: `qwen2.5-coder:3b` → fallback `qwen3.5:4b` → `phi4-mini:3.8b`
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
   - `REGLAS_JUEGO.md` (las 8 reglas de hierro: un paso por turno, usar `sistemas.js`, cero números mágicos,
     diffs mínimos, `// ESTADO ACTUAL:`, test visual, doble clic sin servidor y respuestas cortas)
   - `PROMPTS_SUGERIDOS.txt` (las 7 capas)
   - `_plantilla/` (oculta en Windows) con `index.html`, `style.css`, `sistemas.js`, `game.js` y un `.gitignore`;
     y `mi-primer-juego/`, una copia lista para usar. La plantilla se regenera en cada instalación; tus
     juegos no se tocan.
   - `INICIAR_AGENTE.bat` / `iniciar_agente.sh` (lanzador con menú de juegos que abre solo `game.js` para
     editar) y, en Windows, un acceso directo en el Escritorio
   - Extras: `.aider.model.settings.yml` y `.aider.model.metadata.json` (fijan el contexto de 16K en
     Aider, que si no lo recalcula por su cuenta; el lanzador se los pasa con ruta absoluta porque Aider corre
     dentro de la carpeta de cada juego).
   - Si hay git, cada juego tiene su propio repositorio, así el mapa de código de Aider no mezcla juegos.
6. Instala Aider en un `.venv` dentro de esa carpeta (Aider requiere Python 3.10–3.12; si no hay uno
   compatible, instala Python 3.12 con winget o usa `uv` para descargarlo).
7. Prueba que el modelo cargue y muestra un resumen con el primer prompt para pegar en Aider.

Los scripts son idempotentes: se pueden volver a ejecutar sin tocar tus juegos (los archivos de la raíz que
cambian se respaldan como `.bak`). Si venís de una versión anterior con un único `index.html` suelto en
`AgenteJuegos`, el instalador lo mueve a `juego-anterior/` y lo podés seguir editando desde el lanzador.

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
