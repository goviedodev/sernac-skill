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

## 🧩 El desafío con Jido.ai

En Jido, no hay un "AI que lee instrucciones y decide". En cambio, tienes:

| Primitiva | Rol |
|-----------|-----|
| **Action** | Unidad de trabajo atómica con schema de entrada/salida |
| **Workflow** | Composición de Actions (con caminos condicionales) |
| **Agent** | GenServer con estado validado que coordina Actions |
| **Sensor** | Proceso que monitorea eventos externos |
| **Directive** | Instrucción dinámica para que el Agent decida la siguiente Action |

El problema que identificaste:

> *"Aquí se toman decisiones por la IA, pero no sé cómo encajar que esas decisiones se transformen en decisiones dentro de Jido, para que interactúe con el usuario."*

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

### Flujo: Decisions → Actions → User Interaction

El patrón clave es:

```
  Agent recibe mensaje del usuario
        │
        ▼
  [Decider] ¿Qué sigue?
        │
        ├── Si necesita AI → jido_ai (Claude) → devuelve decisión estructurada
        ├── Si necesita preguntar → envía mensaje a LiveView via PubSub
        │                        → se queda en receive esperando respuesta
        └── Si necesita navegar → ejecuta script Node.js/Playwright externo
        │
        ▼
  Ejecuta la Action correspondiente
        │
        ▼
  Actualiza estado del Agent
        │
        ▼
  Vuelve al loop
```

---

## 🧠 Mapeo SERNAC → Jido Actions

### Flujo completo como máquina de estados

```
[start]
   │
   ▼
[collect_problem] ← pregunta al usuario qué pasó
   │                   (usa LLM para extraer datos del relato)
   ▼
[extract_data] ← si faltan datos, pregunta uno por uno
   │               (usa LLM para decidir qué falta)
   ▼
[draft_text] ← redacta el texto formal del reclamo
   │             (usa LLM con contexto)
   ▼
[present_for_approval] ← MUESTRA al usuario, ESPERA respuesta
   │                       (PubSub → LiveView → receive)
   │  ┌── si rechaza o pide cambios ──→ vuelve a draft_text
   ▼  └── si aprueba ──→ continúa
[confirm_data] ← resumen final, pide RUT y clave
   │
   ▼
[login_claveunica] ← ejecuta browser automation
   │
   ▼
[navigate_reclamo] ← navega portal SERNAC
   │
   ▼
[fill_form] ← completa el formulario
   │
   ▼
[submit] ← envía y captura folio
   │
   ▼
[show_result] ← muestra folio al usuario
   │
   [done]
```

### Cada paso como una Action de Jido

#### 1. Actions conversacionales (con LLM)

> El módulo `Sernac.LLM` es un wrapper alrededor de `jido_ai` + `instructor_ex`
> que llama a Claude y parsea la respuesta estructurada.

```elixir
defmodule Sernac.Actions.CollectProblem do
  use Jido.Action,
    name: "collect_problem",
    description: "Pide al usuario que describa su problema y extrae datos",
    schema: [
      user_message: [type: :string, required: true]
    ],
    output_schema: [
      empresa: [type: :string],
      producto: [type: :string],
      fecha: [type: :string],
      descripcion: [type: :string],
      solicitud: [type: :string],
      monto: [type: :integer]
    ]

  def run(%{user_message: message}, _opts) do
    # Usa jido_ai / instructor_ex para llamar a Claude
    # y extraer datos estructurados del relato del usuario
    Sernac.LLM.extract_reclamo_data(message)
  end
end
```

#### 2. Actions con pausa para input del usuario (el truco clave)

```elixir
defmodule Sernac.Actions.PresentForApproval do
  use Jido.Action,
    name: "present_for_approval",
    schema: [
      texto: [type: :string, required: true],
      solicitud: [type: :string, required: true],
      monto: [type: :integer],
      user_id: [type: :string, required: true]
    ]

  def run(attrs, _opts) do
    # 1. Enviar al frontend
    Phoenix.PubSub.broadcast(
      Sernac.PubSub,
      "user:#{attrs.user_id}",
      {:ask_approval, %{texto: attrs.texto, solicitud: attrs.solicitud, monto: attrs.monto}}
    )

    # 2. Esperar respuesta del usuario (el LiveView la envía como mensaje OTP)
    receive do
      {:user_response, :approved} ->
        {:ok, %{aprobado: true}}

      {:user_response, {:changes, cambios}} ->
        {:ok, %{aprobado: false, cambios: cambios}}

      {:user_response, :cancel} ->
        {:error, :cancelled_by_user}
    after
      :timer.minutes(30) ->
        {:error, :approval_timeout}
    end
  end
end
```

#### 3. Actions de automatización (browser)

```elixir
defmodule Sernac.Actions.LoginClaveUnica do
  use Jido.Action,
    name: "login_clave_unica",
    schema: [
      rut: [type: :string, required: true],
      password: [type: :string, required: true]
    ]

  def run(attrs, _opts) do
    # Ejecuta script Node.js/Playwright externo
    case System.cmd("node", [
      "priv/scripts/login_claveunica.js",
      attrs.rut,
      attrs.password
    ], timeout: 30_000) do
      {output, 0} ->
        {:ok, %{logged_in: true, output: output}}
      {error, _exit_code} ->
        {:error, error}
    end
  end
end
```

---

## 🔄 El "Decider": Cómo el Agent elige la siguiente Action

Hay **dos enfoques** complementarios:

### Enfoque A: Máquina de estados determinista (recomendado para flujos fijos)

```elixir
defmodule Sernac.Agents.ReclamoAgent do
  use Jido.Agent,
    name: "sernac_reclamo_agent",
    state: %{
      step: :start,
      datos: %{},
      texto_aprobado: false,
      user_id: nil
    }

  # Transiciones de estado usando Directives
  def handle_directive(:next_step, %{step: :start} = state) do
    {:ok, :collect_problem, state}
  end

  def handle_directive(:next_step, %{step: :problem_collected} = state) do
    # Si faltan datos, preguntar
    if missing_data?(state.datos) do
      {:ok, :extract_data, state}
    else
      {:ok, :draft_text, state}
    end
  end

  def handle_directive(:next_step, %{step: :text_drafted, texto_aprobado: false} = state) do
    {:ok, :present_for_approval, state}
  end

  def handle_directive(:next_step, %{step: :text_approved} = state) do
    {:ok, :confirm_data, state}
  end

  def handle_directive(:next_step, %{step: :credentials_received} = state) do
    {:ok, :login_claveunica, state}
  end

  def handle_directive(:next_step, %{step: :logged_in} = state) do
    {:ok, :navigate_reclamo, state}
  end

  def handle_directive(:next_step, %{step: :form_submitted} = state) do
    {:ok, :show_result, state}
  end
end
```

### Enfoque B: Decisor vía LLM (para decisiones más flexibles)

```elixir
defmodule Sernac.Actions.DecideNextStep do
  use Jido.Action,
    name: "decide_next_step",
    schema: [
      estado_actual: [type: :map, required: true],
      mensaje_usuario: [type: :string],
      acciones_disponibles: [type: {:list, :string}, required: true]
    ],
    output_schema: [
      siguiente_accion: [type: :string],
      parametros: [type: :map]
    ]

  def run(attrs, _opts) do
    # Pregunta al LLM qué acción ejecutar basado en el contexto
    prompt = """
    Eres un agente que gestiona reclamos del SERNAC.
    Estado actual: #{inspect(attrs.estado_actual)}
    Mensaje del usuario: #{attrs.mensaje_usuario}
    Acciones disponibles: #{inspect(attrs.acciones_disponibles)}

    ¿Cuál es la siguiente acción a ejecutar?
    """

    with {:ok, decision} <- Sernac.LLM.decide(prompt) do
      {:ok, decision}
    end
  end
end
```

---

## ⚡ El patrón "Send & Receive" para conversaciones

Este es el **corazón** de la solución. En Jido, como los Agents son GenServers, pueden pausar su ejecución y esperar input del usuario:

```
Agent ejecuta Action "ask_question"
  → envía pregunta a LiveView via PubSub
  → ejecuta receive {}  ← se pausa aquí
  → LiveView muestra la pregunta al usuario
  → usuario responde
  → LiveView envía :user_response al Agent
  → Agent recibe el mensaje y CONTINÚA
  → ejecuta la siguiente Action
```

### Código del LiveView (Phoenix)

```elixir
defmodule SernacWeb.ReclamoLive do
  use Phoenix.LiveView

  def handle_info({:ask_approval, %{texto: texto, solicitud: solicitud, monto: monto}}, socket) do
    {:noreply, assign(socket, modal: :approval, texto: texto, solicitud: solicitud, monto: monto)}
  end

  def handle_event("approve", _, socket) do
    # Enviar respuesta al Agent
    send(socket.assigns.agent_pid, {:user_response, :approved})
    {:noreply, assign(socket, modal: nil)}
  end

  def handle_event("request_changes", %{"changes" => changes}, socket) do
    send(socket.assigns.agent_pid, {:user_response, {:changes, changes}})
    {:noreply, assign(socket, modal: nil)}
  end
end
```

---

## 🖥️ Browser Automation Bridge

Para la parte de navegación del portal SERNAC, necesitas un puente con Node.js/Playwright:

```
priv/scripts/
├── package.json
├── login_claveunica.js    ← login + navegación
├── fill_form.js           ← llenar formulario
└── submit_reclamo.js      ← enviar y capturar folio
```

```elixir
# En Elixir, se llama así:
def run(attrs, _opts) do
  case System.cmd("node", [
    "priv/scripts/fill_form.js",
    attrs.empresa,
    attrs.descripcion,
    to_string(attrs.monto)
  ], timeout: 60_000) do
    {output, 0} ->
      {:ok, Jason.decode!(output)}
    {error, _} ->
      {:error, error}
  end
end
```

---

## 📁 Estructura del proyecto recomendada

```
sernac_jido/
├── mix.exs
├── docker-compose.yml               ← Postgres (contenedor "sernac-skill")
├── .env                             ← credenciales locales (NO se commitea)
├── config/
├── lib/
│   ├── sernac/
│   │   ├── application.ex
│   │   ├── repo.ex                 ← Sernac.Repo (AshPostgres.Repo)
│   │   ├── actions/
│   │   │   ├── collect_problem.ex
│   │   │   ├── extract_data.ex
│   │   │   ├── draft_text.ex
│   │   │   ├── present_for_approval.ex
│   │   │   ├── confirm_data.ex
│   │   │   ├── login_claveunica.ex
│   │   │   ├── navigate_reclamo.ex
│   │   │   ├── fill_form.ex
│   │   │   ├── submit.ex
│   │   │   └── show_result.ex
│   │   ├── agents/
│   │   │   └── reclamo_agent.ex
│   │   ├── workflows/
│   │   │   └── reclamo_workflow.ex
│   │   ├── reclamos/                ← dominio Ash de persistencia
│   │   │   ├── reclamos.ex          ← Sernac.Reclamos (Ash.Domain)
│   │   │   └── reclamo.ex           ← Sernac.Reclamos.Reclamo (Ash.Resource)
│   │   ├── llm/
│   │   │   └── client.ex           ← wrapper para jido_ai
│   │   └── browser/
│   │       └── bridge.ex           ← llamadas a Node.js
│   └── sernac_web/
│       ├── endpoints.ex
│       └── live/
│           └── reclamo_live.ex     ← chat UI
├── priv/
│   ├── repo/
│   │   └── migrations/             ← generadas por ash_postgres
│   └── scripts/
│       ├── package.json
│       ├── login_claveunica.js
│       └── fill_form.js
└── test/
    └── sernac/
        ├── actions_test/
        ├── agents_test/
        └── reclamos_test/
```

---

## 🗄️ Persistencia: Ash Framework + Postgres (Docker)

Por ahora el único dato que necesitamos persistir es el **número de folio/ticket** que SERNAC
entrega al confirmar el envío del reclamo (ver Action `submit` / `show_result` más abajo). Todo
lo demás (RUT, clave, texto del reclamo en borrador) vive solo en el estado transitorio del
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
  use AshPostgres.Repo, otp_app: :sernac
end
```

```elixir
# lib/sernac/reclamos/reclamos.ex
defmodule Sernac.Reclamos do
  use Ash.Domain

  resources do
    resource Sernac.Reclamos.Reclamo
  end
end
```

```elixir
# lib/sernac/reclamos/reclamo.ex
defmodule Sernac.Reclamos.Reclamo do
  use Ash.Resource,
    otp_app: :sernac,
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

El Action `show_result` (último paso del flujo, ver mapeo más abajo) recibe el folio devuelto
por `submit` y lo persiste con Ash antes de mostrárselo al usuario:

```elixir
defmodule Sernac.Actions.ShowResult do
  use Jido.Action,
    name: "show_result",
    schema: [
      folio: [type: :string, required: true]
    ]

  def run(%{folio: folio}, _opts) do
    Sernac.Reclamos.Reclamo
    |> Ash.Changeset.for_create(:registrar, %{folio: folio})
    |> Ash.create()
    |> case do
      {:ok, _reclamo} -> {:ok, %{folio: folio, guardado: true}}
      {:error, error} -> {:error, error}
    end
  end
end
```

---

## 🔐 Seguridad

- **NUNCA guardar RUT o contraseñas en estado persistente del Agent**
- Las credenciales de ClaveÚnica se piden en el Action `confirm_data` y se pasan directamente al script de browser, sin almacenarlas
- El Agent state solo guarda datos del reclamo (empresa, descripción, etc.) en memoria, no en Postgres
- **La única persistencia en base de datos es el folio/ticket de SERNAC** (`Sernac.Reclamos.Reclamo`) — nada de RUT, clave, ni texto del reclamo se escribe en la tabla
- Credenciales de Postgres (`sernac-skill`) fuera del repo, vía `.env` / variables de entorno
- Timeout de 30 min en las pausas `receive` para evitar procesos zombies

---

## 📦 Dependencias (mix.exs)

```elixir
defp deps do
  [
    {:jido, "~> 2.3"},
    {:jido_ai, "~> 0.1"},     # integración con LLMs (Claude)
    {:instructor_ex, "~> 0.1"}, # llamadas estructuradas a LLMs
    {:phoenix, "~> 1.7"},
    {:phoenix_liveview, "~> 0.20"},
    {:phoenix_pubsub, "~> 2.1"},
    {:ash, "~> 3.0"},           # persistencia declarativa
    {:ash_postgres, "~> 2.0"},  # data layer Postgres para Ash
    {:jason, "~> 1.4"}
  ]
end
```

---

## 🧪 Testing

```elixir
defmodule Sernac.Actions.CollectProblemTest do
  use ExUnit.Case

  test "extrae datos del relato del usuario" do
    assert {:ok, %{empresa: "Phoenix", monto: 5_000_000}} =
      Sernac.LLM.MockClient.extract_reclamo_data(
        "Me llama una cobranza llamada Phoenix de forma insistente..."
      )
  end
end
```

---

> **Versión**: 1.1.0 | **Basado en**: skill sernac-reclamo v1.1.0 | **Julio 2026**
> Cambios en 1.1.0: persistencia del folio SERNAC con Ash Framework + Postgres (Docker, contenedor `sernac-skill`)
