# 🏛️ SERNAC Reclamo — Arquitectura para Jido.ai (Elixir)

> Documentación de cómo replicar el patrón de la skill SERNAC en **Jido.ai**,
> un framework de agentes autónomos para Elixir construido sobre OTP/BEAM.

---

## 📋 Contexto: ¿Qué logramos con la skill original?

La skill `sernac-reclamo` (SKILL.md) es un conjunto de instrucciones que cualquier AI coding assistant puede leer para:

1. Conversar con el usuario para entender su problema
2. Extraer datos clave (empresa, fecha, descripción, solicitud)
3. Redactar el texto formal del reclamo y **presentarlo para aprobación**
4. Iniciar sesión con ClaveÚnica en el portal SERNAC
5. Navegar el portal y llenar el formulario
6. Enviar y devolver el número de folio

El **loop conversacional** se ve así:

```
Usuario → AI → lee SKILL.md → decide qué hacer (preguntar, navegar, etc.)
           ↑                                          |
           └────── te pregunta si falta algo ─────────┘
```

---

## 🧩 El desafío con Jido

> **Nota (Julio 2026)**: esta sección describía la librería `jido` de forma especulativa,
> antes de tenerla instalada. Ya está implementada (ver `elixir/sernac_jido/`) y la API real
> de `jido ~> 2.3` es distinta a lo que se documentó originalmente — no hay `Workflow` ni
> `handle_directive/2`, y no hace falta bloquear el proceso con `receive`. Lo que sigue refleja
> la librería real.

En Jido, no hay un "AI que lee instrucciones y decide". En cambio, tienes:

| Primitiva | Rol |
|-----------|-----|
| **Agent** | Struct inmutable + módulo que guarda estado y expone `cmd/2` |
| **Action** | Unidad de trabajo validada (`use Jido.Action`, `run(params, context)`) |
| **Signal** | Mensaje con envelope estilo CloudEvents que entra al sistema (`Jido.Signal`) |
| **Directive** | Struct que describe un efecto que el runtime debe ejecutar (Emit, Spawn, Schedule, Stop...) — **nunca** modifica el estado del Agent |
| **AgentServer** | GenServer que corre el Agent en producción: recibe Signals, llama `cmd/2`, ejecuta las Directives que devuelve |
| **Jido instance** (`use Jido, otp_app: ...`) | Supervisor de la app que arranca/ubica/detiene AgentServers (`Sernac.Jido` en este proyecto) |

`cmd/2` es el contrato central: `{agent, directives} = MyAgent.cmd(agent, {MiAction, params})`.
El Agent devuelto está siempre completo (el resultado de la Action ya se fusionó en su estado);
las directives son efectos que el runtime debe ejecutar, nunca mutan estado directamente.

El problema que identificaste originalmente ("¿cómo encajan las decisiones de la IA con Jido
para que interactúe con el usuario?") se resuelve así: **no hay que meter la decisión dentro
del Agent**. El LiveView (o quien maneje la conversación) decide qué Signal mandar según el
`step` actual del Agent; el Agent solo valida la transición y actualiza su estado. Cuando el
"decidir qué sigue" necesita LLM (Días 2+), eso vive en una Action (`Sernac.LLM.decide/1`), no
en un callback especial del framework.

---

## 🏗️ Arquitectura propuesta

### Capas del sistema

```
┌──────────────────────────────────────────────────────────┐
│                    Phoenix App                             │
│                                                           │
│  ┌─────────────────┐    ┌────────────────────────────┐   │
│  │  LiveView (UI)   │ ←→ │  Jido Agent (por sesión)  │   │
│  │  Chat burbuja    │    │  GenServer con estado     │   │
│  │  Formularios     │    │  Máquina de estados       │   │
│  └─────────────────┘    └──────────┬─────────────────┘   │
│                                    │                       │
│                     ┌──────────────┼──────────────┐       │
│                     ▼              ▼              ▼       │
│             ┌────────────┐ ┌────────────┐ ┌──────────┐  │
│             │ jido_ai    │ │ Actions    │ │ Browser  │  │
│             │ (LLM calls)│ │ (lógica    │ │ Bridge   │  │
│             │ extractar, │ │  de neg.)  │ │ (Node.js │  │
│             │ redactar)  │ │            │ │ Playwright) │
│             └────────────┘ └────────────┘ └──────────┘  │
└──────────────────────────────────────────────────────────┘
```

### Flujo real: Signal → AgentServer → cmd/2 → Directives

```
  LiveView (handle_event) o cualquier caller
        │
        ▼
  Jido.AgentServer.call(pid, Signal.new!(tipo, data, source: ...))
        │
        ▼
  AgentServer resuelve el Signal a una Action vía `signal_routes`
        │
        ▼
  Agent.cmd(agent, {Action, params})  ← puro, corre Action.run/2
        │
        ▼
  {agent_actualizado, directives}
        │
        ├── El estado ya viene fusionado (sin paso extra de "aplicar")
        └── AgentServer ejecuta las directives (ej. Emit → PubSub, Spawn, Schedule)
        │
        ▼
  call/3 devuelve {:ok, agent_actualizado} al caller (síncrono)
        │
        ▼
  LiveView re-renderiza según agent.state.step
```

No hay un "loop" que corre solo ni un proceso bloqueado esperando: cada signal es un
request/response síncrono (`AgentServer.call/3`). El Agent simplemente queda "parqueado" en un
`step` hasta que llega el próximo signal — eso ya es la pausa, sin necesitar `receive`.

---

## 🧠 Mapeo SERNAC → Jido Actions

> Todo lo que sigue ya está implementado y probado end-to-end en `elixir/sernac_jido/`,
> incluido el LLM (vía Gemini) y la persistencia del folio:
> `esperando_relato → [pidiendo_dato] → esperando_aprobacion → para_presentar → listo`, ver
> `Sernac.Agents.ReclamoAgent` y `Sernac.Actions.{RecibirRelato,ResponderDato,Aprobar,
> Rechazar,RegistrarFolio,Reiniciar}`. Lo único del plan original que no se construyó es la
> automatización de browser (`login_claveunica`/`navigate_reclamo`/`fill_form`/`submit`) — se
> reemplazó por el paso manual `para_presentar`, ver el diagrama de arriba y "Browser
> Automation Bridge".

### Flujo real como máquina de estados (`step` del Agent)

```
[esperando_relato] ← pregunta al usuario qué pasó
   │                   (LLM extrae datos del relato — Sernac.Actions.RecibirRelato)
   │
   ├── falta un dato obligatorio ──→ [pidiendo_dato] ← pregunta ese dato puntual
   │                                     │  (Sernac.Actions.ResponderDato, vuelve a
   │                                     │   RecibirRelato.avanzar/1 hasta que no falte nada)
   │                                     └────────────┐
   │                                                  ▼
   └── están todos los datos ────→ [esperando_aprobacion] ← MUESTRA el borrador
                                        │  (LLM redacta el texto — Sernac.Actions.RecibirRelato)
                                        │
                                        ├── rechaza / pide cambios ──→ vuelve a [esperando_relato]
                                        │
                                        └── aprueba (Sernac.Actions.Aprobar) ──▼
                                                                      [para_presentar]
                                            La persona copia el texto y lo presenta ELLA MISMA
                                            en el portal SERNAC con su propia ClaveÚnica, y
                                            vuelve con el folio que le dieron.
                                                                            │
                                            (Sernac.Actions.RegistrarFolio) │
                                                                            ▼
                                                                        [listo]
                                            Folio persistido en Postgres vía Ash. "reiniciar"
                                            vuelve a [esperando_relato].
```

**Por qué no hay `login_claveunica` / `navigate_reclamo` / `fill_form` / `submit` /
`show_result` como Actions del Agent**: el plan original (ver `elixir/START_PROMPT.md`, Día 4)
automatizaba con Playwright hasta el envío del formulario, corriendo esa automatización *dentro*
del proceso web. Eso sigue sin existir: la ClaveÚnica de la persona (identidad digital nacional)
nunca puede pasar por el estado del Agent, por un Signal, ni por el proceso del LiveView — y
automatizar un login humano ahí bloquearía ese proceso los minutos que tarda. En su lugar,
`Sernac.Actions.Aprobar` deja el reclamo ya aprobado en disco
(`priv/scripts/reclamo_pendiente.json`) y el paso `para_presentar` le muestra a la persona el
comando `mix sernac.presentar`: un *Mix.Task* aparte —no una Action del Agent— que sí abre el
navegador, deja que la persona escriba su ClaveÚnica ahí, y desde ese momento llena el
formulario y lo envía de verdad (`priv/scripts/submit_reclamo.js`, ver "Browser Automation
Bridge" más abajo). El copiar/pegar manual + `Sernac.Actions.RegistrarFolio` sigue disponible
como respaldo.

### Cada paso como una Action de Jido

#### 1. Actions conversacionales (con LLM) — implementado

> `Sernac.LLM` es un wrapper sobre `ReqLLM.generate_object/3` y `ReqLLM.generate_text/2`
> (el cliente HTTP que usa `jido_ai` por debajo). **No hace falta el paquete `instructor`**:
> `req_llm` ya trae `generate_object/3`, que valida el resultado contra un schema
> NimbleOptions (el mismo formato que usan las Actions de Jido) — agregar `instructor`
> habría sido una segunda librería redundante para lo mismo.
>
> Usa **Google Gemini** (`google:gemini-2.5-flash`, `GOOGLE_API_KEY`) en vez de Claude —
> no hay key de Anthropic disponible. `req_llm` es agnóstico del proveedor: el resto de la
> arquitectura (Agent, Actions, signal_routes) no cambia, solo el string de `@model` en
> `Sernac.LLM` y qué variable de entorno se lee.

```elixir
# lib/sernac/llm.ex
defmodule Sernac.LLM do
  @behaviour Sernac.LLM.Client

  @model "google:gemini-2.5-flash"
  @campos [:empresa, :producto, :fecha, :descripcion, :solicitud, :monto]

  @extract_schema [
    empresa: [type: :string, doc: "Nombre de la empresa reclamada"],
    producto: [type: :string, doc: "Producto o servicio involucrado"],
    fecha: [type: :string, doc: "Fecha del incidente, como texto libre"],
    descripcion: [type: :string, doc: "Descripción del problema"],
    solicitud: [type: :string, doc: "Qué solución pide el usuario"],
    monto: [type: :integer, doc: "Monto en pesos chilenos involucrado, 0 si no aplica"],
    # No está en @campos: es una sugerencia opcional (una de los 6 mercados reales de
    # la cuadrícula del portal, ver "Experimento: detección de bot post-login" más
    # abajo), no un dato obligatorio — si el modelo no está seguro, queda en nil.
    mercado: [type: :string, doc: "Categoría del portal SERNAC que mejor calza, o vacío"]
  ]

  @impl true
  def extract_reclamo_data(relato, datos_previos) do
    prompt = "Extraé estos datos del relato... (ver código para el prompt completo)"
    ReqLLM.generate_object(@model, prompt, @extract_schema)
  end

  @impl true
  def draft_text(datos) do
    case ReqLLM.generate_text(@model, "Redactá el reclamo con estos datos: #{inspect(datos)}") do
      {:ok, response} -> {:ok, ReqLLM.Response.text(response)}
      error -> error
    end
  end

  def campo_faltante(datos), do: Enum.find(@campos, &(Map.get(datos, &1) in [nil, ""]))
end
```

Las Actions no llaman a `ReqLLM` directamente ni a `Sernac.LLM` a secas: pasan por
`Sernac.LLM.client/0` (`Application.get_env(:sernac_jido, :llm_client, Sernac.LLM)`), que en
`:test` apunta a `Sernac.LLM.MockClient` — así `mix test` nunca pega a la red ni necesita
`GOOGLE_API_KEY`. Ambos implementan el behaviour `Sernac.LLM.Client`
(`extract_reclamo_data/2`, `draft_text/1`).

```elixir
# lib/sernac/actions/recibir_relato.ex
defmodule Sernac.Actions.RecibirRelato do
  use Jido.Action,
    name: "recibir_relato",
    schema: [relato: [type: :string, required: true]]

  alias Sernac.LLM

  def run(%{relato: relato}, context) do
    datos_previos = context.state[:datos] || %{}

    with {:ok, datos} <- LLM.client().extract_reclamo_data(relato, datos_previos) do
      avanzar(datos)
    end
  end

  # Si falta un campo obligatorio, pide ese dato puntual (step: :pidiendo_dato).
  # Si no falta nada, redacta el texto con LLM y pasa a :esperando_aprobacion.
  # Reutilizado por Sernac.Actions.ResponderDato para el loop de "pedir el siguiente dato".
  def avanzar(datos) do
    case LLM.campo_faltante(datos) do
      nil ->
        with {:ok, texto} <- LLM.client().draft_text(datos) do
          {:ok, %{step: :esperando_aprobacion, datos: datos, texto: texto, campo_pendiente: nil}}
        end

      campo ->
        {:ok,
         %{step: :pidiendo_dato, datos: datos, campo_pendiente: to_string(campo), texto: LLM.pregunta_para(campo)}}
    end
  end
end
```

`context` (segundo argumento de `run/2`) trae `context.state` (el estado actual del Agent) y
`context.agent` (el struct completo) — así `RecibirRelato` puede leer los datos ya recolectados
en turnos anteriores y no perderlos si el relato del usuario solo aporta un dato nuevo.
`Sernac.Actions.ResponderDato` (signal `"responder_dato"`) sigue el mismo mecanismo: guarda la
respuesta puntual en `datos[campo_pendiente]` y llama a `RecibirRelato.avanzar/1` para decidir
si falta otro dato o ya se puede redactar.

#### 2. Por qué no hace falta pausar el proceso (el "truco" real)

La versión original de este documento mostraba una Action con `Phoenix.PubSub.broadcast/3`
seguido de un `receive ... after :timer.minutes(30)` bloqueante. **Eso no es necesario ni es el
patrón real de Jido**: cada turno de la conversación es un signal independiente y síncrono
(`AgentServer.call/3`). "Esperar la respuesta del usuario" es, en la práctica, no hacer nada —
el Agent se queda parqueado en `step: :esperando_aprobacion` hasta que llega el próximo signal
(`"aprobar"` o `"rechazar"`), lo cual puede pasar en un segundo o en media hora, sin que ningún
proceso quede bloqueado ni haya riesgo de zombies:

```elixir
defmodule Sernac.Actions.RecibirRelato do
  use Jido.Action,
    name: "recibir_relato",
    schema: [relato: [type: :string, required: true]]

  # No hay pausa: solo deja el texto pendiente de aprobación y devuelve.
  def run(%{relato: relato}, _context) do
    {:ok, %{step: :esperando_aprobacion, texto: relato}}
  end
end
```

```elixir
defmodule Sernac.Actions.Aprobar do
  use Jido.Action, name: "aprobar"

  # Este Action corre recién cuando el LiveView manda el signal "aprobar",
  # en su propio call/3 — no hay nada esperando entre medio. No inventa ni persiste
  # ningún folio: la persona todavía tiene que presentar el reclamo ella misma.
  def run(_params, _context) do
    {:ok, %{step: :para_presentar}}
  end
end
```

El folio real llega recién cuando la persona vuelve del portal y lo pega, en un signal
`"registrar_folio"` aparte — ahí sí se persiste con Ash:

```elixir
defmodule Sernac.Actions.RegistrarFolio do
  use Jido.Action,
    name: "registrar_folio",
    schema: [folio: [type: :string, required: true]]

  def run(%{folio: folio}, _context) do
    Sernac.Reclamos.Reclamo
    |> Ash.Changeset.for_create(:registrar, %{folio: folio})
    |> Ash.create()
    |> case do
      {:ok, reclamo} -> {:ok, %{step: :listo, folio: reclamo.folio}}
      {:error, %Ash.Error.Invalid{}} -> {:ok, %{step: :para_presentar, error_folio: "..."}}
    end
  end
end
```

El LiveView (ver sección "Cómo el Agent 'espera' al usuario" más abajo) es quien manda el
signal correcto según el botón que el usuario apretó — el Agent no necesita saber que existe
un humano del otro lado, solo procesa signals.

Si en el futuro un paso sí necesita avisarle proactivamente algo al LiveView sin que este lo
pida (p. ej. Día 4: el browser automation tarda 20 segundos y no queremos bloquear la
request), ahí sí se usa una `Directive.Emit` con dispatch a PubSub — ver esa sección.

#### 3. Actions de automatización (browser)

> ⚠️ **Este ejemplo quedó descartado** — se conserva porque muestra dos errores que vale
> la pena no repetir:
>
> 1. **Pasar la clave como argumento de comando la expone**: el argv de un proceso es
>    visible con `ps` para cualquier usuario de la máquina. Nunca mandes un secreto así.
> 2. **`System.cmd/3` no tiene opción `:timeout`** — sus opciones son `:into`, `:cd`,
>    `:env`, `:arg0`, `:stderr_to_stdout`, `:parallelism` y `:lines`. `timeout: 30_000`
>    se ignora en silencio: la llamada bloquea hasta que el proceso termine. Si necesitás
>    un límite de tiempo, envolvelo en un `Task` y usá `Task.yield/2` + `Task.shutdown/2`.
>
> La decisión que se tomó es más simple y más segura: **la aplicación nunca ve las
> credenciales**. El script abre el navegador, se detiene en la pantalla de ClaveÚnica, y
> la persona escribe su RUT y su clave ahí. Ver `Sernac.Browser.Bridge` y
> `priv/scripts/descubrir.js`.

```elixir
# Así NO (dejado como contraejemplo, ver la nota de arriba):
defmodule Sernac.Actions.LoginClaveUnica do
  use Jido.Action,
    name: "login_clave_unica",
    schema: [
      rut: [type: :string, required: true],
      password: [type: :string, required: true]
    ]

  def run(attrs, _context) do
    case System.cmd("node", [
      "priv/scripts/login_claveunica.js",
      attrs.rut,      # ← visible en `ps`
      attrs.password  # ← visible en `ps`
    ], timeout: 30_000) do  # ← System.cmd ignora :timeout
      {output, 0} -> {:ok, %{logged_in: true, output: output}}
      {error, _exit_code} -> {:error, error}
    end
  end
end
```

---

## 🔄 Cómo el Agent decide qué Action correr: `signal_routes`

La API real no tiene `handle_directive/2` ni un callback especial para "elegir la siguiente
Action" — el Agent declara un mapeo estático **signal type → Action module** con
`signal_routes`, y quien maneja la conversación (el LiveView) es quien elige qué signal mandar
según el `step` actual. El "Decider" no vive dentro del Agent: vive en el caller.

```elixir
defmodule Sernac.Agents.ReclamoAgent do
  use Jido.Agent,
    name: "reclamo_agent",
    description: "Conversación de recolección + aprobación de un reclamo SERNAC",
    schema: [
      step: [type: :atom, default: :esperando_relato],
      datos: [type: :map, default: %{}],
      campo_pendiente: [type: :string, default: ""],
      texto: [type: :string, default: ""],
      folio: [type: :string, default: ""],
      error_folio: [type: :string, default: ""]
    ],
    signal_routes: [
      {"enviar_relato", Sernac.Actions.RecibirRelato},
      {"responder_dato", Sernac.Actions.ResponderDato},
      {"aprobar", Sernac.Actions.Aprobar},
      {"rechazar", Sernac.Actions.Rechazar},
      {"registrar_folio", Sernac.Actions.RegistrarFolio},
      {"reiniciar", Sernac.Actions.Reiniciar}
    ]
end
```

(Este es el `Sernac.Agents.ReclamoAgent` real, sin simplificar — ver
`lib/sernac/agents/reclamo_agent.ex`.)

Un signal solo tiene efecto si el Agent está en el `step` correcto: por ejemplo mandar
`"aprobar"` estando en `:esperando_relato` corre igual la Action (el routing es por tipo de
signal, no por estado), así que cada Action valida el estado que le corresponde si hace falta
protegerse de transiciones fuera de orden. En este proyecto simplificado el LiveView no deja
mandar el signal equivocado porque solo renderiza los botones válidos para el `step` actual.

Para el **Enfoque B (decisor vía LLM)** de la versión original — útil cuando el próximo paso no
es fijo y depende de lo que el usuario haya dicho — el patrón real es: la Action que llama al
LLM devuelve directamente el próximo `step` como parte de su resultado (fusionado al estado),
en vez de un módulo de Action distinto:

```elixir
defmodule Sernac.Actions.ExtractData do
  use Jido.Action,
    name: "extract_data",
    schema: [mensaje: [type: :string, required: true]]

  def run(%{mensaje: mensaje}, context) do
    with {:ok, datos} <- Sernac.LLM.extract_reclamo_data(mensaje, context.state.datos) do
      siguiente_step = if missing_data?(datos), do: :extract_data, else: :draft_text
      {:ok, %{step: siguiente_step, datos: datos}}
    end
  end
end
```

Si en algún punto hace falta encadenar una Action calculada en runtime (no fija en
`signal_routes`), existe `%Directive.RunInstruction{}` — un directive que le pide al runtime
ejecutar una instrucción y enrutar el resultado de vuelta a `cmd/2`. No lo necesitamos todavía
para este flujo.

---

## ⚡ Cómo el Agent "espera" al usuario (sin `receive` bloqueante)

Implementado y probado end-to-end en `lib/sernac_jido_web/live/reclamo_live.ex`. Un
AgentServer por conexión LiveView, arrancado bajo `Sernac.Jido` (el supervisor de la app,
`use Jido, otp_app: :sernac_jido`):

```
mount/3 (si connected?)
  → Sernac.Jido.start_agent(Sernac.Agents.ReclamoAgent, id: "reclamo-#{socket.id}")
  → guarda agent_id en el socket

handle_event("enviar_relato" | "aprobar" | "rechazar" | "reiniciar", ...)
  → pid = Sernac.Jido.whereis(agent_id)
  → {:ok, agent} = Jido.AgentServer.call(pid, Signal.new!(tipo, data, source: "/reclamo_live"))
  → assign(socket, step: agent.state.step, texto: ..., folio: ...)
  → re-render según @step
```

```elixir
defmodule SernacWeb.ReclamoLive do
  use SernacWeb, :live_view

  alias Jido.Signal
  alias Sernac.Agents.ReclamoAgent

  def mount(_params, _session, socket) do
    socket = assign(socket, agent_id: nil, step: :esperando_relato, texto: "", folio: "")

    socket =
      if connected?(socket) do
        agent_id = "reclamo-#{socket.id}"
        {:ok, _pid} = Sernac.Jido.start_agent(ReclamoAgent, id: agent_id)
        assign(socket, agent_id: agent_id)
      else
        socket
      end

    {:ok, socket}
  end

  def terminate(_reason, socket) do
    if agent_id = socket.assigns[:agent_id], do: Sernac.Jido.stop_agent(agent_id)
    :ok
  end

  def handle_event("enviar_relato", %{"relato" => relato}, socket) do
    {:noreply, send_signal(socket, "enviar_relato", %{relato: relato})}
  end

  def handle_event("aprobar", _params, socket), do: {:noreply, send_signal(socket, "aprobar", %{})}
  def handle_event("rechazar", _params, socket), do: {:noreply, send_signal(socket, "rechazar", %{})}

  defp send_signal(socket, type, data) do
    pid = Sernac.Jido.whereis(socket.assigns.agent_id)
    {:ok, agent} = Jido.AgentServer.call(pid, Signal.new!(type, data, source: "/reclamo_live"))
    assign(socket, step: agent.state.step, texto: agent.state.texto, folio: agent.state.folio)
  end
end
```

> Sketch simplificado: el `ReclamoLive` real agrega handlers para `"responder_dato"`,
> `"registrar_folio"` y `"reiniciar"`, más el historial de mensajes del chat y un timeout
> más largo en `AgentServer.call/3` (las llamadas a Gemini pueden tardar más que el default
> de 5s) — ver `lib/sernac_jido_web/live/reclamo_live.ex` para la versión completa.

No hace falta PubSub para este ciclo: cada clic del usuario es un `handle_event` que llama
`AgentServer.call/3` **síncronamente** y obtiene el estado actualizado en la misma respuesta —
el "esperar" es simplemente que el Agent no recibe ningún signal hasta el próximo clic, no un
proceso bloqueado en `receive`.

### Cuándo sí usar Directives + PubSub

> **Estado: implementado.** Es el camino de la presentación con navegador (`"presentar"` →
> `Sernac.Actions.Presentar` → `Sernac.Browser.Sesion`). Lo que sigue describe el patrón tal
> como quedó en el código; ver "Presentación en vivo" más abajo para las piezas concretas.

Esto deja de alcanzar cuando una Action necesita avisarle al LiveView **sin que este se lo haya
pedido en la misma request**. Es exactamente lo que pasa al presentar el reclamo: el navegador
tarda minutos (el login lo hace una persona), y cada paso, cada pregunta y el folio final
nacen del lado del navegador, sin ningún `call` esperándolos. El patrón:

1. El LiveView manda el signal con `AgentServer.cast/2` (asíncrono, no espera respuesta)
2. La Action arranca el trabajo largo (p. ej. bajo un `Task.Supervisor`, o vía
   `%Directive.Spawn{}`) y devuelve de inmediato
3. Cuando el trabajo termina, se emite un `%Directive.Emit{signal: ..., dispatch: {:pubsub, topic: "reclamo:#{agent_id}"}}`
4. El LiveView, que está suscrito a ese tópico (`Phoenix.PubSub.subscribe/2` en `mount/3`),
   recibe el resultado en `handle_info/2` y actualiza la UI

Esto sí es el mecanismo real de "notificación asíncrona" de Jido — reemplaza al
`Phoenix.PubSub.broadcast/3` + `receive` bloqueante que especulaba la versión anterior de este
documento, sin bloquear ningún proceso ni arriesgar timeouts/zombies.

### Presentación en vivo: el navegador bajo el Agent

El navegador se lanza desde la conversación (botón "Presentar mi reclamo") y reporta lo que
hace mientras lo hace. Las piezas:

| Pieza | Rol |
|---|---|
| `priv/scripts/canal.js` | Protocolo NDJSON bidireccional sobre stdout/stdin. Solo se activa con `SERNAC_STREAM`, así que el modo clásico (un JSON al final, `System.cmd`) queda intacto para las tareas Mix |
| `Sernac.Browser.Sesion` | GenServer dueño del `Port`. Traduce cada línea del canal a un Signal y se lo manda al Agent con `AgentServer.cast/2` |
| `Sernac.Actions.Presentar` | Devuelve un `%Directive.Spawn{}` y termina. No espera al navegador |
| `Sernac.Actions.RecibirEventoPortal` | Rutea los cuatro `"portal.*"` al estado que ve la persona |
| `Sernac.Notificaciones` | Arma el `%Directive.Emit{}` con dispatch a `{:pubsub, topic: "reclamo:<id>"}` |
| `priv/scripts/eco_canal.js` | Emula el protocolo sin Playwright, para testear el ciclo completo en milisegundos |

**Dos cosas que no son obvias y costaron encontrar:**

1. **Un `Port` no puede vivir dentro del `AgentServer`.** Su `handle_info/2` solo reconoce
   Signals y unos pocos mensajes internos; los `{port, {:data, …}}` caen en un catch-all que
   los descarta **en silencio**. Ni `Jido.Agent`, ni `Jido.Plugin`, ni `Jido.Sensor` exponen
   un callback para mensajes arbitrarios. De ahí que `Sernac.Browser.Sesion` sea un GenServer
   propio: es el patrón que Jido soporta.

2. **`context.agent_server_pid` no es el pid del AgentServer** cuando la Action corre por
   `AgentServer.call/3`. Jido lo setea con `self()` (`strategy/direct.ex:81`) y ese camino
   ejecuta la Action en una Task efímera, así que apunta a un proceso que muere enseguida —
   los `cast` a ese pid se pierden sin error. Por eso la sesión guarda el **id** del agente y
   resuelve el pid por el Registry en cada aviso.

---

## 🖥️ Browser Automation Bridge

> **Estado actual**: `mix sernac.presentar` (ver arriba) sí llama a este puente para
> presentar el reclamo de verdad — pero corre como un *Mix.Task* aparte, invocado a mano
> desde la terminal, nunca desde el proceso web (`Sernac.Actions.Aprobar` solo deja los
> datos en disco). `Sernac.Browser.Bridge.ejecutar/2` bloquea el proceso que lo llama hasta
> que Playwright termina — está bien para un Mix.Task interactivo, pero llamarlo directo
> desde el LiveView bloquearía ese proceso los minutos que tarda el login humano.

Puente con Node.js/Playwright para inspeccionar la estructura real del portal SERNAC y, con
`mix sernac.presentar`, presentar el reclamo de verdad.

```
priv/scripts/
├── package.json
├── portal.js               ← login/navegación compartidos por los scripts de abajo (implementado)
├── inventario.js            ← extrae la estructura de una pantalla (implementado)
├── descubrir.js             ← recorre el portal y anota selectores reales (implementado)
├── fill_form.js             ← experimento de llenado, nunca clickea enviar (implementado)
├── submit_reclamo.js        ← llena el formulario con el reclamo ya aprobado y lo envía (implementado)
├── llenar_archivo.js        ← aplica llenarReclamo (de submit_reclamo.js) a una página local, para tests
└── inventariar_archivo.js   ← aplica el inventario a una página local (implementado)
```

`submit_reclamo.js` reutiliza el mismo login humano y la misma navegación verificada que
`descubrir.js`/`fill_form.js` (`portal.js`), pero además llena el formulario con el texto ya
aprobado por la persona (nunca datos de prueba) y clickea "Enviar" de verdad — a diferencia de
`fill_form.js`, que es un experimento y nunca envía (ver "Experimento: detección de bot
post-login" más abajo). Como los selectores del formulario real siguen sin estar verificados
(mismo motivo que en "Por qué primero descubrir y no automatizar directo" más abajo),
`submit_reclamo.js` no adivina name/id fijos: asocia cada dato al campo real por su
etiqueta/placeholder (`valorPara/2`, cubierto por
`test/sernac/browser/submit_reclamo_test.exs` contra la página local de prueba), imprime en la
terminal qué llenó con qué antes de enviar, y busca el folio en la pantalla de confirmación con
una expresión regular — si no lo encuentra, deja la captura para que la persona lo lea a mano.
`mix sernac.presentar` guarda ese folio con el mismo `Sernac.Reclamos.Reclamo` que usa
`Sernac.Actions.RegistrarFolio`.

### Experimento: detección de bot post-login

El login siempre lo hace la persona, con su RUT y clave reales, en la página oficial de
ClaveÚnica — eso no cambia. La pregunta abierta era otra: una vez que la sesión ya está
autenticada por un humano, ¿el portal igual nota que lo que sigue (completar el
formulario) lo hace un script? No es algo que se responda razonando, así que
`fill_form.js` lo prueba:

    mix sernac.experimento_llenado "Telecomunicaciones"

Llena los campos vacíos de una categoría con datos de prueba bien marcados
(`*** PRUEBA AUTOMATIZADA — NO ES UN RECLAMO REAL ***`), sin tocar los que el portal ya
prellenó con datos reales de la sesión. Después **se detiene**: reporta si apareció un
captcha nuevo, si el botón de envío quedó habilitado, y si el texto de la pantalla sugiere
algún bloqueo — pero **nunca clickea ese botón**. El navegador queda abierto para que la
persona lo revise; enviar el reclamo de prueba (o no) es una decisión suya, con un clic
suyo. Mismo principio que llevó a no automatizar `submit` en el flujo real: la app puede
mirar la pantalla, pero no decide por la persona.

### Por qué primero descubrir y no automatizar directo

El `SKILL.md` tiene **verificados** los pasos hasta la pantalla de categorías
(`a[href*="sernac.cl/app/consumidor"]`, `#btnClaveUnica`, los botones "Reclamo" →
"Ingresar" → "Acepto y continuar"), pero de los campos del formulario dice textualmente:
*"observados visualmente, no se verificaron los name/ID exactos"*. Y sobre el folio:
*"pendiente de verificar"*.

Automatizar sobre selectores tentativos, en un portal del Estado y con la identidad real
de la persona, produce código que parece completo y no funciona. Por eso `descubrir.js`
recorre lo verificado y **vuelca la estructura real** de cada pantalla, en vez de adivinar.

    mix sernac.descubrir

Deja el detalle en `priv/scripts/descubrimiento.json` y capturas en
`priv/scripts/capturas/` (ambos ignorados por git: pueden contener datos personales de
la sesión). Necesita un navegador visible (`headless: false`, porque la persona tiene que
escribir su RUT y clave en pantalla) — si se corre en una máquina sin `$DISPLAY` (headless,
por SSH sin reenvío de X, CI), el comando lo explica y da alternativas en vez de fallar en
silencio (ver `Mix.Tasks.Sernac.Descubrir.sin_pantalla/1`).

### Credenciales: la aplicación nunca las ve

`descubrir.js` avanza hasta la pantalla de ClaveÚnica y **se detiene**. El RUT y la clave
los escribe la persona en el navegador real; lo mismo el captcha y el 2FA si aparecen. El
script solo espera a que la URL vuelva a `sernac.cl` para seguir. Así las credenciales no
pasan por el estado del Agent, ni por un Signal, ni por argv, ni por los logs. Es el mismo
principio que llevó a descartar la automatización del llenado/envío: la aplicación nunca
maneja la ClaveÚnica de nadie.

### Conversación entre Elixir y los scripts

`Sernac.Browser.Bridge` fija la convención: **stdout lleva únicamente el JSON** del
resultado (es lo que se decodifica), y **stderr queda heredado** del proceso padre, así
el progreso se ve en vivo en la terminal — necesario porque el flujo se detiene esperando
que la persona escriba sus credenciales y tiene que ver esas instrucciones en el momento.

```elixir
{:ok, resultado} = Sernac.Browser.Bridge.ejecutar("descubrir.js")
```

Un script que falla igual emite JSON con lo que sí alcanzó a descubrir; el Bridge lo
conserva en `{:error, {:script_fallo, codigo, cuerpo}}` en vez de descartarlo. En un
descubrimiento, **las fallas también son datos**: si un selector verificado dejó de
funcionar, el inventario de esa pantalla dice con qué reemplazarlo.

---

## 📁 Estructura del proyecto recomendada

Estructura real, generada con `mix phx.new sernac_jido --module Sernac --no-ecto` (Ash
reemplaza al Ecto/Repo por defecto de Phoenix) y ampliada a mano:

```
elixir/sernac_jido/
├── mix.exs
├── docker-compose.yml               ← Postgres (contenedor "sernac-skill")
├── .env                             ← credenciales locales (NO se commitea)
├── .env.example                     ← sí se commitea, como plantilla
├── config/
├── lib/
│   ├── sernac/
│   │   ├── jido.ex                 ← Sernac.Jido (use Jido, otp_app: :sernac_jido) — supervisor de Agents
│   │   ├── repo.ex                 ← Sernac.Repo (AshPostgres.Repo)
│   │   ├── actions/
│   │   │   ├── recibir_relato.ex   ← implementado: extrae datos con LLM y redacta (o pide el próximo dato)
│   │   │   ├── responder_dato.ex   ← implementado: guarda la respuesta a un dato puntual
│   │   │   ├── aprobar.ex          ← implementado: marca step: :para_presentar, no persiste nada
│   │   │   ├── rechazar.ex         ← implementado
│   │   │   ├── reiniciar.ex        ← implementado
│   │   │   └── registrar_folio.ex  ← implementado: persiste el folio que la persona pega manualmente
│   │   ├── agents/
│   │   │   └── reclamo_agent.ex    ← implementado (use Jido.Agent + signal_routes)
│   │   ├── browser/
│   │   │   └── bridge.ex           ← implementado: Sernac.Browser.Bridge (Elixir ↔ Node)
│   │   ├── reclamos/                ← dominio Ash de persistencia (implementado)
│   │   │   ├── reclamos.ex          ← Sernac.Reclamos (Ash.Domain)
│   │   │   └── reclamo.ex           ← Sernac.Reclamos.Reclamo (Ash.Resource)
│   │   ├── llm.ex                  ← implementado: Sernac.LLM (real, vía ReqLLM/Gemini)
│   │   └── llm/
│   │       ├── client.ex           ← implementado: behaviour Sernac.LLM.Client
│   │       └── mock_client.ex      ← implementado: usado en :test (config/test.exs)
│   ├── mix/tasks/
│   │   └── sernac.descubrir.ex     ← implementado: mix sernac.descubrir
│   └── sernac_jido_web/
│       ├── components/
│       │   └── layouts.ex          ← implementado: navbar, selector de temas, footer
│       ├── endpoint.ex
│       └── live/
│           └── reclamo_live.ex     ← implementado: chat UI (ver sección de arriba)
├── priv/
│   ├── repo/
│   │   └── migrations/             ← generadas por ash_postgres
│   └── scripts/                    ← implementado (ver "Browser Automation Bridge")
└── test/
    ├── sernac/
    │   ├── actions_test/            ← implementado
    │   ├── agents_test/             ← implementado
    │   ├── browser/                 ← implementado (tag :browser, excluido por defecto)
    │   └── reclamos_test/           ← implementado
    ├── support/fixtures/            ← página local para probar el inventario sin el portal
    └── sernac_jido_web/
        ├── components/
        │   └── layouts_test.exs     ← implementado (temas del selector)
        └── live/
            └── reclamo_live_test.exs ← implementado (Phoenix.LiveViewTest, flujo completo)
```

> `confirm_data.ex` (el paso 5 del plan original: "resumen final, pide RUT y clave") no se
> implementó como Action separada: las credenciales nunca las pide la aplicación —se escriben
> directamente en el portal real de SERNAC—, y el resumen de los datos estructurados se
> muestra junto al borrador en la misma pantalla de aprobación (`resumen_datos/1` en
> `ReclamoLive`). Un paso aparte habría agregado un clic sin agregar información.
>
> El mismo `extract_reclamo_data/2` que arma el borrador también sugiere a cuál de los 6
> mercados reales del portal pertenece el reclamo (`datos[:mercado]`, ver el schema en
> `Sernac.LLM` más arriba) — se muestra en el resumen y de nuevo en `:para_presentar`,
> junto al link al portal, para que la persona sepa qué tarjeta clickear sin tener que
> adivinar. Es una sugerencia, nunca una certeza: si el modelo no está seguro queda en
> nil y no se muestra nada. El heurístico por palabras clave de `identificarMercado/1`
> en `priv/scripts/portal.js` resuelve lo mismo del lado de los scripts de Node — las
> dos listas de mercados deben mantenerse sincronizadas a mano.
> Tampoco existen `login_claveunica.ex`, `navigate_reclamo.ex`, `fill_form.ex`, `submit.ex` ni
> `show_result.ex` del plan original **como Actions del Agent**: esa automatización corre
> aparte, en `mix sernac.presentar` + `priv/scripts/submit_reclamo.js` (ver "Browser
> Automation Bridge" más arriba), nunca dentro del proceso del Agent/LiveView — el diagrama
> de estados sigue terminando en `para_presentar` + `registrar_folio.ex` como respaldo
> manual.

No hay `workflows/`: no hace falta un módulo `Workflow` separado a este tamaño — el "workflow"
es simplemente la lista de `signal_routes` declarada en el propio Agent.

---

## 🗄️ Persistencia: Ash Framework + Postgres (Docker)

Por ahora el único dato que necesitamos persistir es el **número de folio/ticket** que SERNAC le
entrega a la persona al presentar el reclamo, y que ella pega de vuelta (ver Action
`registrar_folio` más abajo). Todo lo demás (RUT, clave, texto del reclamo en borrador) vive
solo en el estado transitorio del
Agent y **no se guarda en base de datos**.

### Postgres vía Docker

El contenedor se llama **`sernac-skill`**. `docker-compose.yml` en la raíz del proyecto:

```yaml
services:
  sernac-skill:
    image: postgres:16-alpine
    container_name: sernac-skill
    restart: unless-stopped
    environment:
      POSTGRES_USER: sernac
      POSTGRES_PASSWORD: sernac_dev_2026
      POSTGRES_DB: sernac_reclamos_dev
    ports:
      - "5432:5432"
    volumes:
      - sernac_skill_pgdata:/var/lib/postgresql/data

volumes:
  sernac_skill_pgdata:
```

```bash
docker compose up -d          # levanta el contenedor sernac-skill
mix ash.setup                 # crea la BD y corre migraciones (o ash_postgres.generate_migrations + ecto.migrate)
```

> Las credenciales de arriba son solo para desarrollo local. En `config/dev.exs` se leen desde
> variables de entorno (`.env`, no commiteado) en vez de quedar hardcodeadas en `config/prod.exs`.

### Dominio y recurso Ash

```elixir
# lib/sernac/repo.ex
defmodule Sernac.Repo do
  use AshPostgres.Repo, otp_app: :sernac_jido

  def installed_extensions, do: ["ash-functions", "uuid-ossp", "citext"]
  def min_pg_version, do: %Version{major: 16, minor: 0, patch: 0}
end
```

```elixir
# lib/sernac/reclamos/reclamos.ex
defmodule Sernac.Reclamos do
  use Ash.Domain, otp_app: :sernac_jido

  resources do
    resource Sernac.Reclamos.Reclamo
  end
end
```

```elixir
# lib/sernac/reclamos/reclamo.ex
defmodule Sernac.Reclamos.Reclamo do
  use Ash.Resource,
    otp_app: :sernac_jido,
    domain: Sernac.Reclamos,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "reclamos"
    repo Sernac.Repo
  end

  attributes do
    uuid_primary_key :id
    # Único dato que nos interesa guardar por ahora: el folio que entrega SERNAC
    attribute :folio, :string, allow_nil?: false, public?: true
    create_timestamp :inserted_at
  end

  actions do
    defaults [:read]

    create :registrar do
      accept [:folio]
    end
  end

  identities do
    identity :unique_folio, [:folio]
  end
end
```

### Dónde se guarda el folio en el flujo

El Action `Sernac.Actions.RegistrarFolio` recibe el folio que la persona pegó de vuelta —lo
que le entregó el portal SERNAC al presentarlo ella misma— y lo persiste con Ash antes de
mostrarlo. Implementado, con normalización básica y manejo de folio repetido (ver
`lib/sernac/actions/registrar_folio.ex`):

```elixir
defmodule Sernac.Actions.RegistrarFolio do
  use Jido.Action,
    name: "registrar_folio",
    schema: [folio: [type: :string, required: true]]

  def run(%{folio: folio}, _context) do
    case normalizar(folio) do
      {:ok, folio} -> persistir(folio)
      {:error, motivo} -> {:ok, %{step: :para_presentar, error_folio: motivo}}
    end
  end

  defp persistir(folio) do
    Sernac.Reclamos.Reclamo
    |> Ash.Changeset.for_create(:registrar, %{folio: folio})
    |> Ash.create()
    |> case do
      {:ok, reclamo} -> {:ok, %{step: :listo, folio: reclamo.folio, error_folio: nil}}
      {:error, %Ash.Error.Invalid{}} ->
        {:ok, %{step: :para_presentar, error_folio: "Ese folio ya estaba registrado."}}
    end
  end
end
```

---

## 🔐 Seguridad

- **NUNCA guardar RUT o contraseñas en estado persistente del Agent**
- Las credenciales de ClaveÚnica nunca las pide ni las ve la aplicación: la persona las
  escribe directamente en el portal real de SERNAC, en su propio navegador, en el paso
  `para_presentar`
- El Agent state solo guarda datos del reclamo (empresa, descripción, etc.) en memoria, no en Postgres
- **La única persistencia en base de datos es el folio/ticket de SERNAC** (`Sernac.Reclamos.Reclamo`) — nada de RUT, clave, ni texto del reclamo se escribe en la tabla
- Credenciales de Postgres (`sernac-skill`) fuera del repo, vía `.env` / variables de entorno
- No hay `receive` bloqueante en ninguna Action (ver sección de arriba), por lo tanto no hay
  riesgo de procesos zombies esperando una respuesta que nunca llega — el Agent simplemente
  queda parqueado en su `step` hasta el próximo signal, sin timeout que gestionar

---

## 📦 Dependencias (mix.exs)

Versiones reales resueltas en `elixir/sernac_jido/mix.exs`. No hay dependencia a `instructor`
(ni existe `instructor_ex` en Hex con ese nombre) — `jido_ai` ya trae `req_llm`, que resuelve
la extracción estructurada vía `ReqLLM.generate_object/3` sin agregar una segunda librería:

```elixir
defp deps do
  [
    {:jido, "~> 2.3"},
    {:jido_ai, "~> 2.2"},       # trae req_llm — implementado (Sernac.LLM, hoy vía Gemini)
    {:phoenix, "~> 1.8.9"},
    {:phoenix_live_view, "~> 1.2.0"},
    {:ash, "~> 3.30"},           # persistencia declarativa
    {:ash_postgres, "~> 2.11"},  # data layer Postgres para Ash
    {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
    {:excoveralls, "~> 0.18", only: :test},
    {:jason, "~> 1.4"}
  ]
end
```

---

## 🧪 Testing

Siguiendo las usage-rules del propio `jido` ("Start with pure `cmd/2` tests, then add
AgentServer integration tests"), hay tres niveles, todos implementados:

1. **Actions aisladas** — llamar `Action.run/2` directo:

```elixir
defmodule Sernac.Actions.RecibirRelatoTest do
  use ExUnit.Case, async: true

  test "deja el relato pendiente de aprobación" do
    assert {:ok, %{step: :esperando_aprobacion, texto: "me cobraron de más"}} =
             Sernac.Actions.RecibirRelato.run(%{relato: "me cobraron de más"}, %{})
  end
end
```

2. **Agent puro vía `cmd/2`** — sin AgentServer, sin proceso extra:

```elixir
defmodule Sernac.Agents.ReclamoAgentTest do
  use Sernac.DataCase, async: true  # Aprobar persiste con Ash, necesita sandbox

  test "recorre el flujo completo" do
    agent = Sernac.Agents.ReclamoAgent.new()
    {agent, _directives} = Sernac.Agents.ReclamoAgent.cmd(agent, {Sernac.Actions.RecibirRelato, %{relato: "algo pasó"}})
    assert agent.state.step == :esperando_aprobacion

    {agent, _directives} = Sernac.Agents.ReclamoAgent.cmd(agent, Sernac.Actions.Aprobar)
    assert agent.state.step == :listo
  end
end
```

3. **Integración vía LiveView** (`Phoenix.LiveViewTest`) — pasa por `AgentServer.call/3` de
   verdad, en un proceso aparte del test; como Ecto Sandbox usa `:manual` mode, hay que
   permitirle explícitamente al proceso del Agent usar la conexión del test:

```elixir
defmodule SernacWeb.ReclamoLiveTest do
  use SernacWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  test "un usuario completa el flujo de reclamo de punta a punta", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view |> form("form", %{"relato" => "algo pasó"}) |> render_submit()

    # el Agent corre en su propio proceso (AgentServer) — hay que sumarlo al sandbox
    for {_id, pid} <- Sernac.Jido.list_agents(),
        do: Ecto.Adapters.SQL.Sandbox.allow(Sernac.Repo, self(), pid)

    view |> element("button", "Aprobar texto") |> render_click()

    html = view |> form("form", %{"folio" => "R2026W11298159"}) |> render_submit()
    assert html =~ "Folio guardado"
  end
end
```

---

> **Versión**: 1.5.0 | **Basado en**: skill sernac-reclamo v1.1.0 | **Julio 2026**
> Cambios en 1.5.0: el agente pregunta lo que el formulario exige y el relato no menciona
> (`Sernac.Formularios` + schema versionado en `priv/formularios/`, destilado por
> `mix sernac.schema`), traduciendo respuestas en lenguaje natural a los valores exactos del
> portal. Y presenta el reclamo desde la propia conversación, mostrando el avance en vivo y
> preguntando si el portal pide algo inesperado — con Port + NDJSON + `Directive.Emit` a
> PubSub (ver "Presentación en vivo"). `mix sernac.presentar` sigue existiendo como camino
> de terminal, sin avance en vivo.
> Cambios en 1.4.0: `mix sernac.presentar` + `priv/scripts/submit_reclamo.js` presentan el
> reclamo de verdad (login humano con ClaveÚnica, después el script llena el formulario con
> el texto ya aprobado y envía). Sigue sin haber automatización de browser *dentro* del
> proceso web/Agent — corre como Mix.Task aparte, precisamente para no bloquear el LiveView
> ni recibir la ClaveÚnica en ese proceso. `Sernac.Actions.Aprobar` deja los datos en disco
> para que ese comando los tome; el copiar/pegar manual queda como respaldo.
> Cambios en 1.1.0: persistencia del folio SERNAC con Ash Framework + Postgres (Docker, contenedor `sernac-skill`)
> Cambios en 1.2.0: corregida toda la documentación de Jido para reflejar la API real de
> `jido ~> 2.3` (`Agent`/`cmd/2`, `Action`, `Signal`, `Directive`, `AgentServer`,
> `signal_routes`) en vez del diseño especulativo original (`Workflow`, `handle_directive/2`,
> `receive` bloqueante).
> Cambios en 1.3.0: flujo completo funcionando end-to-end en `elixir/sernac_jido/` (49 tests),
> incluida la extracción/redacción con LLM real (Gemini vía `req_llm`) y la persistencia del
> folio. Se descartó la automatización de browser para login/llenado/envío del formulario
> (Días 4-5 del plan original) a favor de un paso manual: la persona presenta el reclamo en
> su propio navegador con su propia ClaveÚnica y pega el folio de vuelta
> (`Sernac.Actions.RegistrarFolio`). `descubrir.js`/`Sernac.Browser.Bridge` quedan como
> tooling opcional de descubrimiento, no forman parte del flujo activo.
