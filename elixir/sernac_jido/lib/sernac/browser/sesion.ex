defmodule Sernac.Browser.Sesion do
  @moduledoc """
  Dueño del proceso de Playwright mientras presenta un reclamo, y traductor de su canal
  NDJSON a Signals de Jido.

  ## Por qué es un proceso aparte y no vive dentro del Agent

  Un `Port` le manda mensajes de Erlang crudos a su proceso dueño (`{port, {:data, …}}`).
  El `Jido.AgentServer` no tiene forma de recibirlos: su `handle_info/2` solo reconoce
  Signals y unos pocos mensajes internos, y **descarta todo lo demás en silencio** — ni
  `Jido.Agent`, ni `Jido.Plugin`, ni `Jido.Sensor` exponen un callback para mensajes
  arbitrarios. Así que el Port necesita su propio GenServer, que es este, y que traduce
  cada línea del canal a un Signal que el Agent sí entiende (`Jido.AgentServer.cast/2`).

  ## Por qué acá no se bloquea nada

  `Sernac.Browser.Bridge.ejecutar/2` usa `System.cmd/3`, que bloquea hasta que el script
  termina: sirve para una tarea Mix interactiva, pero colgaría el proceso web los minutos
  que tarda un login humano. Acá el Port es asíncrono — el navegador avanza y esta sesión
  solo reacciona a lo que va llegando.

  ## El ciclo de una pregunta

      script → {"tipo":"pregunta","id":3,…} → esta sesión → Signal "portal.pregunta" → Agent
                                                                                        ↓
      script ← {"tipo":"respuesta","id":3,…} ← responder/3 ←── la persona contesta en la web

  Se registra por el id de su agente (`Sernac.Browser.Registry`), así la respuesta la
  encuentra sin pasear pids adentro de los Signals.
  """

  use GenServer, restart: :temporary

  require Logger

  alias Jido.Signal
  alias Sernac.Browser.Bridge

  # El navegador puede quedar esperando a la persona varios minutos (login, captcha, 2FA,
  # responder lo que falte). Si en todo ese tiempo no llega ni una línea, se da por colgado.
  @sin_señales_ms 15 * 60 * 1000

  # Tope por línea del Port. El resultado final con todos los pasos es lo más largo que
  # viaja; igual se buferean los fragmentos por si alguna lo excede.
  @largo_linea 262_144

  @type opts :: [
          agente_id: String.t(),
          destino: pid() | nil,
          script: String.t(),
          args: [String.t()]
        ]

  @doc "Nombre registrado de la sesión de un agente, exista o no."
  @spec via(String.t()) :: {:via, Registry, {module(), String.t()}}
  def via(agente_id), do: {:via, Registry, {Sernac.Browser.Registry, agente_id}}

  @doc "La sesión de navegador de un agente, o `nil` si no hay ninguna corriendo."
  @spec whereis(String.t()) :: pid() | nil
  def whereis(agente_id) do
    case Registry.lookup(Sernac.Browser.Registry, agente_id) do
      [{pid, _}] -> pid
      [] -> nil
    end
  end

  @spec start_link(opts()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: via(Keyword.fetch!(opts, :agente_id)))
  end

  @doc """
  Contesta una pregunta que el navegador dejó pendiente.

  `id` es el correlativo que vino en el Signal `"portal.pregunta"`: el script descarta
  cualquier respuesta con otro id, para no escribir en un campo la respuesta de otro.
  """
  @spec responder(String.t(), integer(), String.t()) :: :ok | {:error, :sin_sesion}
  def responder(agente_id, id, valor) do
    case whereis(agente_id) do
      nil -> {:error, :sin_sesion}
      pid -> GenServer.cast(pid, {:responder, id, valor})
    end
  end

  @doc "Corta la sesión y cierra el navegador."
  @spec detener(String.t()) :: :ok
  def detener(agente_id) do
    case whereis(agente_id) do
      nil -> :ok
      pid -> GenServer.stop(pid, :normal)
    end
  end

  @impl true
  def init(opts) do
    directorio = Bridge.directorio_scripts()
    script = Keyword.fetch!(opts, :script)

    with :ok <- Bridge.verificar_dependencias(directorio),
         {:ok, node} <- ejecutable_node() do
      port = abrir_port(node, directorio, script, Keyword.get(opts, :args, []))

      estado = %{
        port: port,
        agente_id: Keyword.fetch!(opts, :agente_id),
        destino: Keyword.get(opts, :destino),
        buffer: "",
        timer: nil
      }

      {:ok, reprogramar_timeout(estado)}
    else
      {:error, motivo} -> {:stop, motivo}
    end
  end

  defp ejecutable_node do
    case System.find_executable("node") do
      nil -> {:error, {:falta_node, "No encontré `node` en el PATH."}}
      ruta -> {:ok, ruta}
    end
  end

  defp abrir_port(node, directorio, script, args) do
    Port.open({:spawn_executable, node}, [
      :binary,
      :exit_status,
      :hide,
      {:line, @largo_linea},
      args: [script | args],
      cd: directorio,
      # Enciende el modo NDJSON del script (ver priv/scripts/canal.js). Sin esto emitiría
      # un único JSON al final, que es el modo que usan las tareas Mix.
      env: [{~c"SERNAC_STREAM", ~c"1"}]
    ])
  end

  # Playwright imprime líneas completas casi siempre, pero el Port puede cortar una línea
  # larga en fragmentos `:noeol`: se acumulan hasta que llega el `:eol` que la cierra.
  @impl true
  def handle_info({port, {:data, {:noeol, fragmento}}}, %{port: port} = estado) do
    {:noreply, %{estado | buffer: estado.buffer <> fragmento}}
  end

  def handle_info({port, {:data, {:eol, fragmento}}}, %{port: port} = estado) do
    linea = estado.buffer <> fragmento
    procesar(linea, estado)

    {:noreply, reprogramar_timeout(%{estado | buffer: ""})}
  end

  def handle_info({port, {:exit_status, status}}, %{port: port} = estado) do
    Logger.info("Sernac.Browser.Sesion: el navegador terminó con código #{status}")
    avisar(estado, "portal.terminado", %{tipo: "terminado", status: status})

    {:stop, :normal, estado}
  end

  def handle_info(:sin_señales, estado) do
    Logger.warning("Sernac.Browser.Sesion: sin señales del navegador, se corta la sesión")
    avisar(estado, "portal.terminado", %{tipo: "terminado", status: "timeout"})

    {:stop, :normal, estado}
  end

  def handle_info(_otro, estado), do: {:noreply, estado}

  @impl true
  def handle_cast({:responder, id, valor}, estado) do
    mensaje = Jason.encode!(%{tipo: "respuesta", id: id, valor: valor})
    Port.command(estado.port, mensaje <> "\n")

    {:noreply, reprogramar_timeout(estado)}
  end

  @impl true
  def terminate(_motivo, %{port: port}) do
    # Cerrar el Port le manda EOF al script, que lo toma como señal de cierre y apaga el
    # navegador (ver canal.js) — si no, quedaría un Chromium huérfano por reclamo.
    if is_port(port) and Port.info(port) != nil, do: Port.close(port)
    :ok
  end

  def terminate(_motivo, _estado), do: :ok

  # Cada línea del canal es un evento; se traduce al Signal que el Agent sabe rutear. Una
  # línea ilegible se registra y se sigue: el navegador está abierto y con la sesión del
  # portal viva, cortar todo por un mensaje suelto sería peor.
  defp procesar(linea, estado) do
    case Jason.decode(String.trim(linea)) do
      {:ok, %{"tipo" => tipo} = evento} ->
        avisar(estado, signal_de(tipo), normalizar(evento))

      {:ok, _sin_tipo} ->
        :ok

      {:error, _} ->
        Logger.debug("Sernac.Browser.Sesion: línea no-JSON ignorada: #{inspect(linea)}")
    end
  end

  defp signal_de("pregunta"), do: "portal.pregunta"
  defp signal_de("resultado"), do: "portal.resultado"
  defp signal_de(_progreso), do: "portal.progreso"

  # Las claves del canal llegan como string (salen de `Jason.decode/1`), pero las Actions
  # trabajan con átomos. La conversión es por lista blanca y no con `String.to_atom/1`: lo
  # que entra por acá lo escribe un proceso externo, y crear átomos con eso es una fuga de
  # memoria que nunca se recupera.
  @claves %{
    "tipo" => :tipo,
    "id" => :id,
    "campo" => :campo,
    "paso" => :paso,
    "estado" => :estado,
    "detalle" => :detalle,
    "motivo" => :motivo,
    "folio" => :folio,
    "pendientes" => :pendientes,
    "valor" => :valor,
    "ok" => :ok,
    "espera_maxima_ms" => :espera_maxima_ms
  }

  defp normalizar(evento) do
    for {clave, valor} <- evento, Map.has_key?(@claves, clave), into: %{} do
      {@claves[clave], valor}
    end
  end

  # El pid del agente se resuelve por su id en cada aviso, no se guarda al arrancar.
  #
  # `context.agent_server_pid` —lo obvio para pasárselo desde la Action— **no sirve acá**:
  # Jido lo setea con `self()` del proceso que ejecuta la instrucción, y en el camino de
  # `AgentServer.call/3` esa es una Task efímera que muere apenas termina la Action. Los
  # casts a ese pid se pierden en silencio (fue exactamente lo que pasó la primera vez).
  # El Registry de la instancia sí devuelve siempre el AgentServer vivo.
  #
  # `destino` permite apuntar a otro proceso; lo usan los tests del canal para recibir los
  # Signals sin levantar un agente completo.
  defp avisar(estado, tipo, datos) do
    señal = Signal.new!(tipo, datos, source: "/browser/sesion")

    case estado.destino || Sernac.Jido.whereis(estado.agente_id) do
      nil ->
        Logger.debug("Sernac.Browser.Sesion: no hay agente #{estado.agente_id} a quien avisar")

      pid ->
        Jido.AgentServer.cast(pid, señal)
    end
  end

  defp reprogramar_timeout(estado) do
    if estado.timer, do: Process.cancel_timer(estado.timer)
    %{estado | timer: Process.send_after(self(), :sin_señales, @sin_señales_ms)}
  end
end
