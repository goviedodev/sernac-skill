# 🚀 Prompt de inicio para construir SERNAC Reclamo en Jido.ai

> Copia y pega esto como instrucción inicial para un agente de código (Claude Code, Cline, etc.)
> para que empiece a construir el proyecto desde cero.

> **Estado (Julio 2026)**: este prompt ya se ejecutó — `elixir/sernac_jido/` tiene el flujo
> completo implementado y probado (49 tests), incluido el LLM (Gemini) y la persistencia del
> folio. Los pasos 6-9 de abajo (`login_claveunica`, `navigate_reclamo`, `fill_form`, `submit`)
> **se descartaron**: automatizar el envío del formulario exigiría que la app reciba la
> ClaveÚnica de la persona, su identidad digital nacional, y en celular ni siquiera es posible.
> Se reemplazaron por un paso manual — la persona presenta el reclamo ella misma y pega el
> folio de vuelta. Ver `elixir/ARCHITECTURE.md` para el diseño real y actualizado; lo que sigue
> queda como registro del plan original, no como la fuente de verdad.

---

## Instrucción para el agente

```
Construye un sistema en Elixir + Jido.ai para automatizar reclamos ante el SERNAC (Chile).

## Stack
- Elixir 1.17+
- Phoenix 1.7+ con LiveView
- Jido ~> 2.3 (framework de agentes)
- jido_ai + instructor_ex (para llamadas a Claude)
- Ash Framework (~> 3.0) + AshPostgres (~> 2.0) para persistencia
- Postgres levantado vía Docker (contenedor `sernac-skill`)
- Node.js scripts con Playwright (para automatización del navegador)

## Contexto
Ya existe una skill en SKILL.md que documenta el flujo completo del proceso SERNAC
en un formato que un AI coding assistant puede leer. El objetivo es replicar ese flujo
como una aplicación Elixir donde un agente Jido coordina el proceso.

Lee el archivo `.agents/skills/sernac-reclamo/SKILL.md` (desde la raíz del proyecto)
o `../.agents/skills/sernac-reclamo/SKILL.md` (si ejecutas desde `elixir/`) para
entender el flujo completo del reclamo SERNAC.
Luego lee `elixir/ARCHITECTURE.md` para ver el diseño arquitectónico propuesto.

## Flujo a implementar (máquina de estados del Agent)

El agente Jido debe implementar esta secuencia de estados:

1. collect_problem   ← Pregunta al usuario qué pasó. Usa LLM para extraer datos.
2. extract_data      ← Si faltan datos (empresa, fecha, etc.), pregunta uno por uno.
3. draft_text        ← Redacta el texto formal del reclamo usando LLM.
4. present_for_approval ← MUESTRA el texto al usuario y ESPERA su aprobación.
                      ← El usuario puede aprobar, pedir cambios, o cancelar.
5. confirm_data      ← Muestra resumen final, pide RUT y clave ClaveÚnica.
6. login_claveunica  ← Ejecuta browser automation para iniciar sesión.
7. navigate_reclamo  ← Navega el portal hasta el formulario.
8. fill_form         ← Completa el formulario con los datos aprobados.
9. submit            ← Envía el reclamo y captura el número de folio.
10. show_result      ← Persiste el folio en Postgres (vía Ash) y lo muestra al usuario.

## Implementación concreta

### Día 1: Setup del proyecto
1. Crea un nuevo proyecto Phoenix: `mix phx.new sernac_jido`
2. Agrega dependencias: jido, jido_ai, instructor_ex, phoenix_liveview, phoenix_pubsub, ash, ash_postgres
3. Crea la estructura de carpetas:
   - lib/sernac/actions/
   - lib/sernac/agents/
   - lib/sernac/workflows/
   - lib/sernac/llm/
   - lib/sernac/browser/
   - lib/sernac/reclamos/     ← dominio y recurso Ash
   - priv/scripts/
4. Configura jido_ai con la API key de Claude (ANTHROPIC_API_KEY)
5. Crea `docker-compose.yml` con Postgres, contenedor llamado `sernac-skill`
   (usuario `sernac`, password `sernac_dev_2026`, db `sernac_reclamos_dev` — ver
   `elixir/ARCHITECTURE.md` para el archivo completo). Levántalo con `docker compose up -d`
6. Configura `Sernac.Repo` (AshPostgres.Repo) apuntando a ese contenedor y corre `mix ash.setup`
7. Define `Sernac.Reclamos.Reclamo` (Ash.Resource) con un único atributo persistido: `folio`
   (string) — es el ÚNICO dato que se guarda en base de datos por ahora. RUT, clave y texto
   del reclamo NO se persisten, viven solo en el estado transitorio del Agent

### Día 2: Actions conversacionales
1. Implementa CollectProblem (toma mensaje del usuario, llama a LLM para extraer datos)
2. Implementa ExtractData (revisa qué falta, pregunta via PubSub, espera receive)
3. Implementa DraftText (toma los datos, llama a LLM para redactar texto formal)
4. Implementa PresentForApproval (envía texto a LiveView, espera receive por aprobación)
5. Implementa ConfirmData (resumen final, pide credenciales)

### Día 3: Agent y Workflow
1. Implementa ReclamoAgent (GenServer con máquina de estados)
2. Implementa el Workflow que conecta las Actions
3. Implementa el manejo de Directives para transiciones de estado
4. Crea el LiveView que se comunica con el Agent via PubSub

### Día 4: Browser automation
1. Crea priv/scripts/package.json con playwright
2. Implementa login_claveunica.js (navega, click #btnClaveUnica, llena RUT y pass)
3. Implementa fill_form.js (completa el formulario según categoría)
4. Implementa submit_reclamo.js (envía y captura folio)
5. Implementa el módulo Sernac.Browser.Bridge (System.cmd a Node.js)
6. Implementa ShowResult para que, al recibir el folio, lo persista con
   `Sernac.Reclamos.Reclamo |> Ash.Changeset.for_create(:registrar, %{folio: folio}) |> Ash.create()`

### Día 5: Tests y polish
1. Tests unitarios para cada Action (con mocks del LLM)
2. Tests de integración del workflow completo
3. Tests del LiveView (usando Phoenix.LiveViewTest)
4. Tests del recurso Ash `Sernac.Reclamos.Reclamo` (creación, unicidad del folio)
5. Manejo de errores: timeout en receive, fallo de browser, folio duplicado, etc.

## Patrón clave: Send & Receive

El patrón más importante es cómo el Agent pausa y espera input del usuario:

```elixir
# En la Action:
def run(attrs, _opts) do
  Phoenix.PubSub.broadcast(...)  # envía pregunta al LiveView
  receive do                     # se pausa
    {:user_response, :approved} -> {:ok, %{aprobado: true}}
    {:user_response, {:changes, c}} -> {:ok, %{aprobado: false, cambios: c}}
  after
    :timer.minutes(30) -> {:error, :timeout}
  end
end
```

```elixir
# En el LiveView:
def handle_event("approve", _, socket) do
  send(socket.assigns.agent_pid, {:user_response, :approved})
  {:noreply, assign(socket, modal: nil)}
end
```

## Importante
- NO guardes RUT ni contraseñas en el estado del Agent
- NO persistas en Postgres nada más que el folio del reclamo — por ahora la única tabla es
  `reclamos` con la columna `folio` (vía el recurso Ash `Sernac.Reclamos.Reclamo`)
- El contenedor de Postgres se llama `sernac-skill` (ver `docker-compose.yml` en
  `elixir/ARCHITECTURE.md`); credenciales solo en `.env` local, nunca commiteadas
- Tiempo máximo de espera por respuesta del usuario: 30 min
- Los scripts de Playwright deben correr con headless: false para ver captchas
- Si ClaveÚnica pide 2FA, el agente debe pedir el código al usuario
- El tono del reclamo debe ser firme cuando el usuario lo pida
```

---

## Uso

```bash
# En tu terminal, inicia el agente con este prompt:
cat elixir/START_PROMPT.md | <comando-para-iniciar-agente>

# O copia y pega el contenido directamente al inicio de la conversación.
```

> 💡 **Recomendación**: Entrega este prompt a un agente de Claude Code o Cline
> junto con los archivos `elixir/ARCHITECTURE.md` y `.agents/skills/sernac-reclamo/SKILL.md`
> para que tenga todo el contexto necesario.
