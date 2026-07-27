defmodule SernacWeb.ReclamoLive do
  @moduledoc """
  Conversación que recolecta los datos del reclamo (con LLM vía `Sernac.LLM`), redacta el
  texto y lo deja pendiente de aprobación (ver `Sernac.Agents.ReclamoAgent`). No hay
  automatización del portal: al aprobar, se le entrega a la persona el texto para copiar
  y el enlace al portal, y vuelve a pegar acá el folio real que le dio SERNAC (ver
  `Sernac.Actions.RegistrarFolio`).

  El historial de mensajes vive solo acá, en los assigns del LiveView: es presentación,
  no estado del reclamo. El Agent sigue siendo la única fuente de verdad del `step` y de
  los datos recolectados.
  """
  use SernacWeb, :live_view

  alias Jido.Signal
  alias Sernac.Agents.ReclamoAgent

  # Las llamadas a Gemini ("thinking" incluido) pueden tardar más que el timeout por
  # defecto de AgentServer.call/3 (5s) — sobre todo con relatos largos.
  @llm_call_timeout :timer.seconds(60)

  @saludo """
  Hola. Te ayudo a preparar un reclamo ante el SERNAC. \
  Contame con tus palabras qué pasó: qué empresa fue, qué producto o servicio, \
  y qué esperás que hagan al respecto.
  """

  @impl true
  def mount(_params, _session, socket) do
    socket =
      assign(socket,
        page_title: "Nuevo reclamo",
        agent_id: nil,
        step: :esperando_relato,
        texto: "",
        folio: "",
        campo_pendiente: "",
        datos: %{},
        error_folio: "",
        mensajes: [mensaje(:asistente, @saludo)]
      )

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

  @impl true
  def terminate(_reason, socket) do
    if agent_id = socket.assigns[:agent_id] do
      Sernac.Jido.stop_agent(agent_id)
    end

    :ok
  end

  @impl true
  def handle_event("enviar_relato", %{"relato" => relato}, socket) do
    {:noreply,
     socket
     |> agregar_mensaje(:usuario, relato)
     |> enviar_signal("enviar_relato", %{relato: relato})}
  end

  def handle_event("responder_dato", %{"respuesta" => respuesta}, socket) do
    {:noreply,
     socket
     |> agregar_mensaje(:usuario, respuesta)
     |> enviar_signal("responder_dato", %{respuesta: respuesta})}
  end

  def handle_event("aprobar", _params, socket) do
    {:noreply,
     socket
     |> agregar_mensaje(:usuario, "Apruebo el texto. Envialo.")
     |> enviar_signal("aprobar", %{})}
  end

  def handle_event("registrar_folio", %{"folio" => folio}, socket) do
    {:noreply, enviar_signal(socket, "registrar_folio", %{folio: folio})}
  end

  def handle_event("rechazar", _params, socket) do
    {:noreply,
     socket
     |> agregar_mensaje(:usuario, "Quiero cambiar el texto.")
     |> enviar_signal("rechazar", %{})}
  end

  def handle_event("reiniciar", _params, socket) do
    {:noreply,
     socket
     |> assign(mensajes: [mensaje(:asistente, @saludo)])
     |> enviar_signal("reiniciar", %{}, agregar_respuesta?: false)}
  end

  defp enviar_signal(socket, tipo, datos, opts \\ []) do
    pid = Sernac.Jido.whereis(socket.assigns.agent_id)

    {:ok, agent} =
      Jido.AgentServer.call(
        pid,
        Signal.new!(tipo, datos, source: "/reclamo_live"),
        @llm_call_timeout
      )

    socket =
      assign(socket,
        step: agent.state.step,
        texto: agent.state.texto || "",
        folio: agent.state.folio || "",
        campo_pendiente: agent.state.campo_pendiente || "",
        datos: agent.state.datos || %{},
        error_folio: agent.state.error_folio || ""
      )

    if Keyword.get(opts, :agregar_respuesta?, true) do
      agregar_respuesta_asistente(socket)
    else
      socket
    end
  end

  # El Agent deja en `texto` la pregunta puntual (cuando falta un dato) o el borrador ya
  # redactado (cuando está listo para aprobación); el borrador se muestra aparte, en su
  # propia tarjeta, así que acá solo va la frase que lo introduce.
  defp agregar_respuesta_asistente(socket) do
    case socket.assigns.step do
      :pidiendo_dato ->
        agregar_mensaje(socket, :asistente, socket.assigns.texto)

      :esperando_aprobacion ->
        agregar_mensaje(socket, :asistente, "Con eso me alcanza. Redacté este reclamo:")

      :para_presentar ->
        # Si volvió acá con un error, ya se muestra junto al campo del folio; no hace
        # falta repetirlo como mensaje.
        if socket.assigns.error_folio == "" do
          agregar_mensaje(
            socket,
            :asistente,
            "Copiá el texto y presentalo en el portal del SERNAC. " <>
              "Cuando te den el folio, volvé y pegámelo acá."
          )
        else
          socket
        end

      :listo ->
        agregar_mensaje(socket, :asistente, "Listo. Guardé tu folio.")

      :esperando_relato ->
        agregar_mensaje(socket, :asistente, "Sin problema. Contame de nuevo qué pasó.")
    end
  end

  defp agregar_mensaje(socket, rol, texto) do
    update(socket, :mensajes, &(&1 ++ [mensaje(rol, texto)]))
  end

  defp mensaje(rol, texto), do: %{rol: rol, texto: String.trim(texto)}

  @pasos ~w(Relato Datos Revisión Presentar Folio)

  defp paso_actual(:esperando_relato), do: 1
  defp paso_actual(:pidiendo_dato), do: 2
  defp paso_actual(:esperando_aprobacion), do: 3
  defp paso_actual(:para_presentar), do: 4
  defp paso_actual(:listo), do: 5

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="space-y-6">
        <.progreso paso={paso_actual(@step)} />

        <section class="overflow-hidden rounded-box border border-base-300 bg-base-100 shadow-sm">
          <div class="space-y-4 p-4 sm:p-6">
            <.burbuja :for={msg <- @mensajes} mensaje={msg} />

            <.resumen_datos :if={@step == :esperando_aprobacion} datos={@datos} />
            <.borrador :if={@step in [:esperando_aprobacion, :para_presentar]} texto={@texto} />
            <.comprobante :if={@step == :listo} folio={@folio} />
          </div>

          <div class="border-t border-base-300 bg-base-200/50 p-4 sm:p-6">
            <.acciones
              step={@step}
              campo_pendiente={@campo_pendiente}
              mensajes={@mensajes}
              texto={@texto}
              error_folio={@error_folio}
              datos={@datos}
            />
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end

  attr :paso, :integer, required: true

  defp progreso(assigns) do
    # @pasos dentro de ~H sería assigns.pasos, no el atributo de módulo.
    assigns = assign(assigns, :pasos, @pasos)

    ~H"""
    <ul class="steps w-full text-xs sm:text-sm">
      <li
        :for={{nombre, n} <- Enum.with_index(@pasos, 1)}
        class={["step", n <= @paso && "step-primary"]}
      >
        {nombre}
      </li>
    </ul>
    """
  end

  attr :mensaje, :map, required: true

  defp burbuja(%{mensaje: %{rol: :usuario}} = assigns) do
    ~H"""
    <div class="flex justify-end">
      <p class="max-w-[85%] whitespace-pre-line rounded-box bg-primary px-4 py-2.5 text-sm leading-relaxed text-primary-content">
        {@mensaje.texto}
      </p>
    </div>
    """
  end

  defp burbuja(assigns) do
    ~H"""
    <div class="flex items-start gap-3">
      <span class="mt-0.5 flex size-7 shrink-0 items-center justify-center rounded-full bg-base-200 text-base-content/70">
        <.icon name="hero-chat-bubble-left-right" class="size-4" />
      </span>
      <p class="max-w-[85%] whitespace-pre-line rounded-box bg-base-200 px-4 py-2.5 text-sm leading-relaxed">
        {@mensaje.texto}
      </p>
    </div>
    """
  end

  attr :datos, :map, required: true

  # Los datos estructurados son los que terminan en los campos del formulario del portal.
  # Se muestran junto al borrador para poder revisar prosa y datos en una sola decisión,
  # antes de aprobar.
  defp resumen_datos(assigns) do
    ~H"""
    <article class="rounded-box border border-base-300 bg-base-100">
      <header class="flex items-center gap-2 border-b border-base-300 px-4 py-2.5">
        <.icon name="hero-clipboard-document" class="size-4 text-base-content/70" />
        <h2 class="text-xs font-semibold uppercase tracking-wide text-base-content/70">
          Datos del reclamo
        </h2>
      </header>
      <dl class="grid grid-cols-1 gap-x-6 gap-y-3 px-4 py-4 sm:grid-cols-2">
        <div :for={{etiqueta, valor} <- resumen_campos(@datos)}>
          <dt class="text-xs text-base-content/55">{etiqueta}</dt>
          <dd class="text-sm">{valor}</dd>
        </div>
      </dl>
    </article>
    """
  end

  defp resumen_campos(datos) do
    [
      {"Empresa", datos[:empresa]},
      {"Producto o servicio", datos[:producto]},
      {"Fecha", datos[:fecha]},
      {"Monto", formatear_monto(datos[:monto])},
      {"Categoría sugerida", datos[:mercado]}
    ]
    |> Enum.map(fn {etiqueta, valor} -> {etiqueta, valor || "—"} end)
  end

  defp formatear_monto(nil), do: nil
  defp formatear_monto(0), do: "No aplica"

  defp formatear_monto(monto) when is_integer(monto) do
    miles =
      monto
      |> Integer.to_string()
      |> String.graphemes()
      |> Enum.reverse()
      |> Enum.chunk_every(3)
      |> Enum.map_join(".", &Enum.join/1)
      |> String.reverse()

    "$#{miles}"
  end

  defp formatear_monto(monto), do: to_string(monto)

  attr :texto, :string, required: true

  defp borrador(assigns) do
    ~H"""
    <article class="rounded-box border border-primary/25 bg-primary/5">
      <header class="flex items-center gap-2 border-b border-primary/20 px-4 py-2.5">
        <.icon name="hero-document-text" class="size-4 text-primary" />
        <h2 class="text-xs font-semibold uppercase tracking-wide text-primary">
          Borrador del reclamo
        </h2>
      </header>
      <div class="max-h-96 overflow-y-auto px-4 py-4">
        <p class="whitespace-pre-line text-sm leading-relaxed">{@texto}</p>
      </div>
    </article>
    """
  end

  attr :folio, :string, required: true

  defp comprobante(assigns) do
    ~H"""
    <article class="rounded-box border border-success/30 bg-success/10 px-4 py-5 text-center">
      <.icon name="hero-check-circle" class="size-8 text-success" />
      <h2 class="mt-2 font-semibold">Folio guardado</h2>
      <p class="mt-3 text-xs uppercase tracking-wide text-base-content/60">Número de folio</p>
      <p class="font-mono text-lg font-bold tracking-tight">{@folio}</p>
      <p class="mt-3 text-xs text-base-content/60">
        Con este número podés seguir el estado de tu reclamo en el portal del SERNAC.
      </p>
    </article>
    """
  end

  attr :step, :atom, required: true
  attr :campo_pendiente, :string, required: true
  attr :mensajes, :list, required: true
  attr :texto, :string, required: true
  attr :error_folio, :string, required: true
  attr :datos, :map, required: true

  defp acciones(%{step: :esperando_relato} = assigns) do
    ~H"""
    <.form for={%{}} id={"relato-#{length(@mensajes)}"} phx-submit="enviar_relato">
      <.input
        type="textarea"
        name="relato"
        value=""
        label="Contanos qué pasó"
        placeholder="Ej: Contraté un plan de internet en marzo y me cobraron el doble durante tres meses. Reclamé por teléfono y no me dieron solución."
        rows="4"
        required
      />
      <.pensando texto="Analizando tu relato…" />
      <.button variant="primary" class="mt-3 gap-2" phx-disable-with="Analizando…">
        <.icon name="hero-paper-airplane" class="size-4" /> Enviar
      </.button>
    </.form>
    """
  end

  defp acciones(%{step: :pidiendo_dato} = assigns) do
    ~H"""
    <.form for={%{}} id={"dato-#{length(@mensajes)}"} phx-submit="responder_dato">
      <.input type="text" name="respuesta" value="" label={etiqueta(@campo_pendiente)} required />
      <.pensando texto="Anotando…" />
      <.button variant="primary" class="mt-3 gap-2" phx-disable-with="Anotando…">
        <.icon name="hero-paper-airplane" class="size-4" /> Responder
      </.button>
    </.form>
    """
  end

  defp acciones(%{step: :esperando_aprobacion} = assigns) do
    ~H"""
    <div class="space-y-3">
      <p class="text-sm text-base-content/70">
        Revisá el borrador. Si algo no te representa, pedí cambios antes de presentarlo.
      </p>
      <div class="flex flex-wrap gap-2">
        <.button variant="primary" class="gap-2" phx-click="aprobar" phx-disable-with="Preparando…">
          <.icon name="hero-shield-check" class="size-4" /> Aprobar texto
        </.button>
        <.button class="gap-2" phx-click="rechazar" phx-disable-with="Volviendo…">
          <.icon name="hero-pencil-square" class="size-4" /> Pedir cambios
        </.button>
      </div>
    </div>
    """
  end

  # El reclamo lo presenta la persona en su propio navegador: en celular la automatización
  # es imposible, y en un servidor exigiría recibir su ClaveÚnica. Acá se le da el texto
  # listo para copiar, el enlace al portal, y un campo para volver con el folio.
  defp acciones(%{step: :para_presentar} = assigns) do
    ~H"""
    <div class="space-y-5">
      <ol class="space-y-3 text-sm">
        <li class="flex gap-3">
          <span class="flex size-6 shrink-0 items-center justify-center rounded-full bg-base-300 text-xs font-semibold">
            1
          </span>
          <div class="space-y-2">
            <p>Copiá el texto del reclamo.</p>
            <button
              id="copiar-reclamo"
              type="button"
              phx-hook=".CopiarTexto"
              data-texto={@texto}
              class="btn btn-primary btn-sm gap-2"
            >
              <.icon name="hero-clipboard-document" class="size-4" /> Copiar reclamo
            </button>
            <p id="aviso-copiado" class="hidden text-xs text-success" role="status"></p>
          </div>
        </li>

        <li class="flex gap-3">
          <span class="flex size-6 shrink-0 items-center justify-center rounded-full bg-base-300 text-xs font-semibold">
            2
          </span>
          <div class="space-y-2">
            <p>Entrá al portal con tu ClaveÚnica y pegá el texto en el formulario.</p>
            <p :if={@datos[:mercado]} class="text-xs text-base-content/70">
              Categoría sugerida en el portal:
              <span class="font-semibold text-base-content">{@datos[:mercado]}</span>
              — confirmala vos, es una sugerencia, no una certeza.
            </p>
            <a
              href="https://www.sernac.cl/app/consumidor/"
              target="_blank"
              rel="noopener noreferrer"
              class="btn btn-sm gap-2"
            >
              <.icon name="hero-arrow-top-right-on-square" class="size-4" /> Abrir portal SERNAC
            </a>
          </div>
        </li>

        <li class="flex gap-3">
          <span class="flex size-6 shrink-0 items-center justify-center rounded-full bg-base-300 text-xs font-semibold">
            3
          </span>
          <div class="w-full space-y-2">
            <p>Cuando SERNAC te dé el número de folio, pegalo acá para guardarlo.</p>
            <.form for={%{}} phx-submit="registrar_folio" class="flex flex-wrap items-end gap-2">
              <div class="min-w-0 flex-1">
                <.input
                  type="text"
                  name="folio"
                  value=""
                  placeholder="Ej: R2026W11298159"
                  required
                />
              </div>
              <.button variant="primary" class="mb-2 gap-2" phx-disable-with="Guardando…">
                <.icon name="hero-check" class="size-4" /> Guardar folio
              </.button>
            </.form>
            <p :if={@error_folio != ""} class="text-sm text-error">{@error_folio}</p>
          </div>
        </li>
      </ol>

      <p class="border-t border-base-300 pt-4 text-xs text-base-content/60">
        Tu ClaveÚnica es tu identidad digital nacional: se escribe solo en el portal
        oficial, en tu propio navegador. Esta aplicación nunca la recibe ni la guarda.
      </p>
    </div>

    <script :type={Phoenix.LiveView.ColocatedHook} name=".CopiarTexto">
      export default {
        mounted() {
          this.el.addEventListener("click", async () => {
            const texto = this.el.dataset.texto
            let copiado = false

            // La API de portapapeles solo existe en contexto seguro (https o localhost).
            // Servido por http:// en una red local, no está disponible.
            if (navigator.clipboard && window.isSecureContext) {
              try {
                await navigator.clipboard.writeText(texto)
                copiado = true
              } catch (_) {}
            }

            if (!copiado) {
              const area = document.createElement("textarea")
              area.value = texto
              area.setAttribute("readonly", "")
              area.style.position = "fixed"
              area.style.opacity = "0"
              document.body.appendChild(area)
              area.select()
              try {
                copiado = document.execCommand("copy")
              } catch (_) {}
              document.body.removeChild(area)
            }

            const aviso = document.getElementById("aviso-copiado")
            if (!aviso) return
            aviso.textContent = copiado
              ? "Copiado. Ya podés pegarlo en el portal."
              : "No se pudo copiar solo: seleccioná el texto de arriba y copialo a mano."
            aviso.className = copiado ? "text-xs text-success" : "text-xs text-warning"
            setTimeout(() => aviso.classList.add("hidden"), 6000)
          })
        }
      }
    </script>
    """
  end

  defp acciones(%{step: :listo} = assigns) do
    ~H"""
    <.button class="gap-2" phx-click="reiniciar" phx-disable-with="Preparando…">
      <.icon name="hero-plus" class="size-4" /> Empezar otro reclamo
    </.button>
    """
  end

  attr :texto, :string, required: true

  defp pensando(assigns) do
    ~H"""
    <p class="mt-3 hidden items-center gap-2 text-sm text-base-content/60 phx-submit-loading:flex">
      <span class="loading loading-dots loading-sm text-primary"></span>
      {@texto}
    </p>
    """
  end

  # El Agent nombra el campo que falta; acá se traduce a una etiqueta para el formulario.
  defp etiqueta("empresa"), do: "Empresa reclamada"
  defp etiqueta("producto"), do: "Producto o servicio"
  defp etiqueta("fecha"), do: "Fecha del problema"
  defp etiqueta("descripcion"), do: "Qué pasó"
  defp etiqueta("solicitud"), do: "Qué solución pedís"
  defp etiqueta("monto"), do: "Monto en pesos (0 si no aplica)"
  defp etiqueta(_otro), do: "Tu respuesta"
end
