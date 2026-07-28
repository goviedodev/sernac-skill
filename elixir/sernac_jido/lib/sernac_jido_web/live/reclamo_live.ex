defmodule SernacWeb.ReclamoLive do
  @moduledoc """
  La conversación completa: recolectar los datos del relato (con LLM vía `Sernac.LLM`),
  redactar el texto, preguntar lo que el formulario del portal exige y el relato no dio
  (`Sernac.Formularios`), y presentarlo. Ver `Sernac.Agents.ReclamoAgent` para la máquina
  de estados.

  ## Dos formas de hablar con el Agent, y por qué

  Casi todo va por `Jido.AgentServer.call/3` **síncrono**: la persona hace algo, el Agent
  responde, y el estado actualizado vuelve en la misma respuesta (`enviar_signal/4`).

  Presentar el reclamo no puede funcionar así: tarda minutos, porque el login con
  ClaveÚnica lo hace una persona a mano en el navegador que se abre. Ese único evento va
  por `cast` (asíncrono) y lo que pasa después llega por **PubSub** a `handle_info/2` —
  cada paso del navegador, cada pregunta que aparece, y el folio final. Es el mecanismo de
  notificación asíncrona de Jido (`Directive.Emit` con dispatch a PubSub, ver
  `Sernac.Notificaciones`), y es lo que permite mostrar el avance en vivo sin bloquear
  esta pantalla.

  La ClaveÚnica nunca pasa por acá: se escribe en el navegador que abre
  `Sernac.Browser.Sesion`, no en esta pantalla.

  El historial de mensajes vive solo acá, en los assigns: es presentación, no estado del
  reclamo. El Agent sigue siendo la única fuente de verdad del `step` y de los datos.
  """
  use SernacWeb, :live_view

  alias Jido.Signal
  alias Sernac.Agents.ReclamoAgent
  alias Sernac.Notificaciones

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
        campo_portal_pendiente: %{},
        datos: %{},
        datos_portal: %{},
        error_folio: "",
        progreso: [],
        pregunta_en_vivo: nil,
        error_presentacion: "",
        mensajes: [mensaje(:asistente, @saludo)]
      )

    socket =
      if connected?(socket) do
        agent_id = "reclamo-#{socket.id}"
        {:ok, _pid} = Sernac.Jido.start_agent(ReclamoAgent, id: agent_id)
        # Mientras el navegador presenta el reclamo, los cambios nacen del otro lado y no
        # hay ningún `call` esperándolos: llegan por acá (ver Sernac.Notificaciones).
        Phoenix.PubSub.subscribe(Sernac.PubSub, Notificaciones.topic(agent_id))
        assign(socket, agent_id: agent_id)
      else
        socket
      end

    {:ok, socket}
  end

  # Novedades del navegador: un paso que avanzó, una pregunta que apareció, el folio que
  # devolvió el portal. Solo se pisan los assigns que el Signal trae — cada Action manda el
  # subconjunto que cambió, no el estado entero.
  @impl true
  def handle_info(%Signal{type: tipo, data: datos}, socket) do
    if tipo == Notificaciones.tipo() do
      {:noreply, socket |> aplicar(datos) |> narrar(datos)}
    else
      {:noreply, socket}
    end
  end

  def handle_info(_otro, socket), do: {:noreply, socket}

  @asignables ~w(step progreso pregunta_en_vivo folio error_folio error_presentacion)a

  defp aplicar(socket, datos) do
    Enum.reduce(@asignables, socket, fn clave, acc ->
      if Map.has_key?(datos, clave), do: assign(acc, clave, datos[clave]), else: acc
    end)
  end

  # Se narran solo los hitos, no cada paso del navegador: el detalle ya se ve en la lista
  # de progreso, y meterlo todo en el chat lo volvería ilegible.
  defp narrar(socket, %{step: :listo}),
    do: agregar_mensaje(socket, :asistente, "Listo. Guardé tu folio.")

  defp narrar(socket, %{step: :pregunta_en_vivo, pregunta_en_vivo: pregunta}) do
    agregar_mensaje(
      socket,
      :asistente,
      "El formulario me pidió un dato que no habíamos hablado: " <>
        pregunta_portal(pregunta["campo"] || %{})
    )
  end

  defp narrar(socket, _datos), do: socket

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

  # El formulario de un campo de lista cerrada trae dos entradas (ver `acciones/1`): lo que
  # la persona escribió con sus palabras gana sobre el desplegable, porque si se tomó el
  # trabajo de escribirlo es que ninguna opción la representaba.
  def handle_event("responder_campo_portal", params, socket) do
    respuesta =
      case String.trim(params["respuesta_libre"] || "") do
        "" -> params["respuesta"] || ""
        libre -> libre
      end

    {:noreply,
     socket
     |> agregar_mensaje(
       :usuario,
       etiqueta_respuesta(socket.assigns.campo_portal_pendiente, respuesta)
     )
     |> enviar_signal("responder_campo_portal", %{respuesta: respuesta})}
  end

  # Único evento que va por `cast` y no por `call`: abrir el navegador y presentar tarda
  # minutos (el login lo hace una persona), así que la pantalla no se queda esperando la
  # respuesta. Lo que pase después llega por PubSub a `handle_info/2`.
  def handle_event("presentar", _params, socket) do
    :ok =
      Jido.AgentServer.cast(
        Sernac.Jido.whereis(socket.assigns.agent_id),
        Signal.new!("presentar", %{}, source: "/reclamo_live")
      )

    {:noreply,
     socket
     |> assign(step: :presentando, progreso: [], error_presentacion: "")
     |> agregar_mensaje(:usuario, "Presentalo vos.")
     |> agregar_mensaje(
       :asistente,
       "Abro el navegador. Escribí tu RUT y tu ClaveÚnica ahí — yo no las veo. " <>
         "Desde ese momento sigo solo y te voy contando."
     )}
  end

  def handle_event("responder_en_vivo", %{"respuesta" => respuesta}, socket) do
    {:noreply,
     socket
     |> agregar_mensaje(:usuario, respuesta)
     |> enviar_signal("responder_en_vivo", %{respuesta: respuesta}, agregar_respuesta?: false)}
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

    socket = reflejar(socket, agent.state)

    if Keyword.get(opts, :agregar_respuesta?, true) do
      agregar_respuesta_asistente(socket)
    else
      socket
    end
  end

  # El Agent limpia sus campos con `nil` (su estado se fusiona con deep merge, ver
  # `Sernac.Actions.Reiniciar`), pero la plantilla espera siempre un valor del tipo
  # correcto: acá se traduce uno a otro.
  @defaults %{
    texto: "",
    folio: "",
    campo_pendiente: "",
    campo_portal_pendiente: %{},
    datos: %{},
    datos_portal: %{},
    error_folio: "",
    progreso: [],
    error_presentacion: ""
  }

  defp reflejar(socket, estado) do
    socket
    |> assign(step: estado.step, pregunta_en_vivo: vacio_a_nil(estado.pregunta_en_vivo))
    |> assign(for {clave, default} <- @defaults, do: {clave, Map.get(estado, clave) || default})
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

      :pidiendo_dato_portal ->
        preguntar_campo_portal(socket)

      :para_presentar ->
        # Si volvió acá con un error, ya se muestra junto al campo del folio; no hace
        # falta repetirlo como mensaje.
        if socket.assigns.error_folio == "" do
          agregar_mensaje(
            socket,
            :asistente,
            "Ya quedó listo. Corré \"mix sernac.presentar\" en tu terminal: se abre un " <>
              "navegador, escribís tu ClaveÚnica ahí, y el reclamo se envía y se guarda solo."
          )
        else
          socket
        end

      :listo ->
        agregar_mensaje(socket, :asistente, "Listo. Guardé tu folio.")

      :esperando_relato ->
        agregar_mensaje(socket, :asistente, "Sin problema. Contame de nuevo qué pasó.")

      # Estos dos los conduce el navegador, no la pantalla: sus mensajes los agrega
      # `narrar/2` cuando llega la novedad por PubSub, no acá.
      paso when paso in [:presentando, :pregunta_en_vivo] ->
        socket
    end
  end

  # El formulario del portal pide datos que ningún relato menciona (medio de pago, N° de
  # cliente…). La primera vez se explica por qué aparecen preguntas nuevas justo después
  # de haber aprobado el texto — si no, parece que el asistente se hubiera desorientado.
  defp preguntar_campo_portal(socket) do
    campo = socket.assigns.campo_portal_pendiente

    socket
    |> introducir_formulario(campo)
    |> agregar_mensaje(:asistente, campo["aviso"] || pregunta_portal(campo))
  end

  defp introducir_formulario(socket, %{"aviso" => aviso}) when not is_nil(aviso), do: socket

  defp introducir_formulario(socket, _campo) do
    if map_size(socket.assigns.datos_portal) == 0 do
      agregar_mensaje(
        socket,
        :asistente,
        "El formulario del SERNAC pide algunos datos más que no mencionaste. " <>
          "Te los pregunto y con eso queda listo."
      )
    else
      socket
    end
  end

  defp agregar_mensaje(socket, rol, texto) do
    update(socket, :mensajes, &(&1 ++ [mensaje(rol, texto)]))
  end

  defp mensaje(rol, texto), do: %{rol: rol, texto: String.trim(texto)}

  # El default del schema del Agent es `%{}`; la UI prefiere `nil` para poder usar `:if`.
  defp vacio_a_nil(valor) when valor in [nil, %{}], do: nil
  defp vacio_a_nil(valor), do: valor

  @pasos ~w(Relato Datos Revisión Formulario Presentar Folio)

  defp paso_actual(:esperando_relato), do: 1
  defp paso_actual(:pidiendo_dato), do: 2
  defp paso_actual(:esperando_aprobacion), do: 3
  defp paso_actual(:pidiendo_dato_portal), do: 4
  defp paso_actual(:para_presentar), do: 5
  defp paso_actual(:presentando), do: 5
  defp paso_actual(:pregunta_en_vivo), do: 5
  defp paso_actual(:listo), do: 6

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
              campo_portal_pendiente={@campo_portal_pendiente}
              mensajes={@mensajes}
              texto={@texto}
              error_folio={@error_folio}
              datos={@datos}
              progreso={@progreso}
              pregunta_en_vivo={@pregunta_en_vivo}
              error_presentacion={@error_presentacion}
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
  attr :campo_portal_pendiente, :map, required: true
  attr :mensajes, :list, required: true
  attr :texto, :string, required: true
  attr :error_folio, :string, required: true
  attr :datos, :map, required: true
  attr :progreso, :list, required: true
  attr :pregunta_en_vivo, :map, default: nil
  attr :error_presentacion, :string, required: true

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

  # Un campo de lista cerrada ofrece las dos vías a propósito: el desplegable con las
  # opciones reales del portal (rápido y sin ambigüedad, la vía normal) y un campo libre
  # para cuando la persona no se reconoce en ninguna etiqueta. Ese texto lo traduce el LLM
  # al valor que el portal acepta (ver `Sernac.Actions.ResponderCampoPortal`), que es lo
  # que hace que esto sea un agente y no un formulario: nadie debería tener que hablar el
  # idioma del formulario.
  defp acciones(%{step: :pidiendo_dato_portal} = assigns) do
    assigns = assign(assigns, :opciones, assigns.campo_portal_pendiente["opciones"] || [])

    ~H"""
    <.form for={%{}} id={"campo-portal-#{length(@mensajes)}"} phx-submit="responder_campo_portal">
      <div :if={@opciones != []} class="space-y-2">
        <.input
          type="select"
          name="respuesta"
          value=""
          label={@campo_portal_pendiente["etiqueta"]}
          prompt="Elegí una opción"
          options={Enum.map(@opciones, &{&1["texto"], &1["valor"]})}
        />
        <.input
          type="text"
          name="respuesta_libre"
          value=""
          label="¿Ninguna calza? Explicalo con tus palabras"
          placeholder="Ej: pagué con la tarjeta del banco"
        />
      </div>

      <.input
        :if={@opciones == []}
        type="text"
        name="respuesta"
        value=""
        label={@campo_portal_pendiente["etiqueta"]}
        required
      />

      <.pensando texto="Anotando…" />
      <.button variant="primary" class="mt-3 gap-2" phx-disable-with="Anotando…">
        <.icon name="hero-paper-airplane" class="size-4" /> Responder
      </.button>
    </.form>
    """
  end

  # Mientras el navegador trabaja no hay nada que responder: se muestra lo que va haciendo.
  # Sin esto la pantalla se vería congelada los minutos que tarda el login.
  defp acciones(%{step: :presentando} = assigns) do
    ~H"""
    <div class="space-y-3">
      <p class="flex items-center gap-2 text-sm">
        <span class="loading loading-dots loading-sm text-primary"></span>
        Presentando el reclamo en el portal…
      </p>
      <.progreso_navegador progreso={@progreso} />
    </div>
    """
  end

  # El formulario pidió algo que la conversación no había previsto (un campo condicional,
  # o un cambio del portal). El navegador quedó abierto esperando: se pregunta acá y la
  # respuesta vuelve por el mismo canal.
  defp acciones(%{step: :pregunta_en_vivo} = assigns) do
    assigns = assign(assigns, :campo, (assigns.pregunta_en_vivo || %{})["campo"] || %{})

    ~H"""
    <div class="space-y-3">
      <p class="text-sm text-base-content/70">
        El navegador está esperando este dato para poder seguir.
      </p>

      <.form for={%{}} id={"en-vivo-#{length(@mensajes)}"} phx-submit="responder_en_vivo">
        <.input
          :if={@campo["opciones"] not in [nil, []]}
          type="select"
          name="respuesta"
          value=""
          label={@campo["etiqueta"]}
          prompt="Elegí una opción"
          options={Enum.map(@campo["opciones"], &{&1["texto"], &1["valor"]})}
          required
        />
        <.input
          :if={@campo["opciones"] in [nil, []]}
          type="text"
          name="respuesta"
          value=""
          label={@campo["etiqueta"] || "Tu respuesta"}
          required
        />
        <.button variant="primary" class="mt-3 gap-2" phx-disable-with="Enviando…">
          <.icon name="hero-paper-airplane" class="size-4" /> Responder
        </.button>
      </.form>

      <.progreso_navegador progreso={@progreso} />
    </div>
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

  # `Sernac.Actions.Aprobar` ya dejó el reclamo en priv/scripts/reclamo_pendiente.json:
  # acá solo se le muestra a la persona el comando que lo presenta de verdad
  # (`mix sernac.presentar`, ver ese Mix.Task y `priv/scripts/submit_reclamo.js`). Ese
  # comando abre su propio navegador — no este LiveView — porque el login humano puede
  # tardar minutos y bloquearía este proceso web. El copiar/pegar manual queda como
  # respaldo, por si la persona prefiere presentarlo ella misma o la automatización no
  # llegó a la pantalla de confirmación.
  defp acciones(%{step: :para_presentar} = assigns) do
    ~H"""
    <div class="space-y-5">
      <article class="rounded-box border border-primary/25 bg-primary/5 p-4 sm:p-5">
        <header class="flex items-center gap-2">
          <.icon name="hero-rocket-launch" class="size-4 text-primary" />
          <h2 class="text-xs font-semibold uppercase tracking-wide text-primary">
            Presentarlo ahora
          </h2>
        </header>
        <p class="mt-2 text-sm">
          Se abre un navegador acá mismo. Escribís tu RUT y tu ClaveÚnica ahí — esta
          aplicación nunca las ve ni las guarda. Desde ese momento sigo solo: elijo la
          categoría, lleno el formulario y lo envío, contándote por acá lo que voy
          haciendo. Si el portal me pide algo que no hablamos, te pregunto.
        </p>
        <p :if={@datos[:mercado]} class="mt-2 text-xs text-base-content/70">
          Categoría: <span class="font-semibold text-base-content">{@datos[:mercado]}</span>
        </p>
        <p :if={@error_presentacion != ""} class="mt-2 text-sm text-error">{@error_presentacion}</p>

        <.button
          variant="primary"
          class="mt-3 gap-2"
          phx-click="presentar"
          phx-disable-with="Abriendo…"
        >
          <.icon name="hero-paper-airplane" class="size-4" /> Presentar mi reclamo
        </.button>

        <p class="mt-3 border-t border-primary/20 pt-3 text-xs text-base-content/60">
          ¿Preferís correrlo desde la terminal? <code class="font-mono">mix sernac.presentar</code>
          hace lo mismo (sin el avance en vivo).
        </p>
      </article>

      <details class="rounded-box border border-base-300 bg-base-100">
        <summary class="cursor-pointer px-4 py-2.5 text-xs font-semibold uppercase tracking-wide text-base-content/70">
          Prefiero presentarlo yo mismo / pegar el folio a mano
        </summary>
        <div class="space-y-3 border-t border-base-300 p-4 text-sm">
          <div class="space-y-2">
            <p>Copiá el texto del reclamo.</p>
            <button
              id="copiar-reclamo"
              type="button"
              phx-hook=".CopiarTexto"
              data-texto={@texto}
              class="btn btn-sm gap-2"
            >
              <.icon name="hero-clipboard-document" class="size-4" /> Copiar reclamo
            </button>
            <p id="aviso-copiado" class="hidden text-xs text-success" role="status"></p>
          </div>

          <a
            href="https://www.sernac.cl/app/consumidor/"
            target="_blank"
            rel="noopener noreferrer"
            class="btn btn-sm gap-2"
          >
            <.icon name="hero-arrow-top-right-on-square" class="size-4" /> Abrir portal SERNAC
          </a>

          <.form for={%{}} phx-submit="registrar_folio" class="flex flex-wrap items-end gap-2">
            <div class="min-w-0 flex-1">
              <.input
                type="text"
                name="folio"
                value=""
                label="Folio (si ya lo tenés)"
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
      </details>

      <p class="border-t border-base-300 pt-4 text-xs text-base-content/60">
        Tu ClaveÚnica es tu identidad digital nacional: se escribe solo en el navegador
        que abre el comando, nunca en esta pantalla. Esta aplicación nunca la recibe ni
        la guarda.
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

  attr :progreso, :list, required: true

  # Lo que el navegador va reportando por el canal, en el orden en que pasó. Es la única
  # ventana que tiene la persona a un proceso que ocurre en otra pantalla.
  defp progreso_navegador(assigns) do
    ~H"""
    <ol :if={@progreso != []} class="rounded-box border border-base-300 bg-base-100 p-3 text-xs">
      <li :for={paso <- @progreso} class="flex items-start gap-2 py-0.5">
        <.icon
          name={if paso["estado"] == "ok", do: "hero-check-circle", else: "hero-exclamation-circle"}
          class={["size-4 shrink-0", (paso["estado"] == "ok" && "text-success") || "text-warning"]}
        />
        <span class="min-w-0">
          {paso["paso"]}
          <span :if={paso["detalle"]} class="text-base-content/60">— {paso["detalle"]}</span>
        </span>
      </li>
    </ol>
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

  # La etiqueta viene del portal real, ya redactada como pregunta ("¿Qué medio de pago
  # utilizó?"), así que se usa tal cual en vez de mantener una traducción a mano por
  # campo: son 45 campos por mercado y cambian cuando SERNAC cambia el formulario.
  defp pregunta_portal(%{"etiqueta" => etiqueta}) when is_binary(etiqueta) and etiqueta != "" do
    if String.ends_with?(etiqueta, "?"), do: etiqueta, else: "#{etiqueta}:"
  end

  defp pregunta_portal(_campo), do: "Me falta un dato más:"

  # En el historial se muestra la etiqueta legible ("Efectivo"), no el código que viaja al
  # portal ("1") — que es lo que manda el desplegable.
  defp etiqueta_respuesta(campo, respuesta) do
    campo
    |> Map.get("opciones", [])
    |> List.wrap()
    |> Enum.find(&(&1["valor"] == respuesta))
    |> case do
      %{"texto" => texto} -> texto
      nil -> respuesta
    end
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
