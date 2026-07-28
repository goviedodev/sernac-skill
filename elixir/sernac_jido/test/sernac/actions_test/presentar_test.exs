defmodule Sernac.Actions.PresentarTest do
  @moduledoc """
  El ciclo asíncrono completo, con un `AgentServer` de verdad: se lanza una sesión de
  navegador (emulada por `priv/scripts/eco_canal.js`, sin Playwright), sus eventos vuelven
  como Signals, y las notificaciones llegan a un suscriptor de PubSub como llegarían al
  LiveView.

  Es el test que verifica que las tres piezas encajan: Port → Signal → Directive → PubSub.
  """
  use Sernac.DataCase, async: false

  alias Jido.Signal
  alias Sernac.Actions.Aprobar
  alias Sernac.Agents.ReclamoAgent
  alias Sernac.Browser.Sesion
  alias Sernac.Notificaciones

  # El emulador ignora la ruta del reclamo que se le pasa al final; lo que importa es que
  # habla el mismo protocolo que submit_reclamo.js.
  defp usar_emulador(args) do
    Application.put_env(:sernac_jido, :presentacion_script, {"eco_canal.js", args})
    on_exit(fn -> Application.delete_env(:sernac_jido, :presentacion_script) end)
  end

  setup do
    agente_id = "test-presentar-#{System.unique_integer([:positive])}"
    {:ok, pid} = Sernac.Jido.start_agent(ReclamoAgent, id: agente_id)

    # El AgentServer corre en su propio proceso: sin esto no puede tocar la base cuando
    # persiste el folio.
    Ecto.Adapters.SQL.Sandbox.allow(Sernac.Repo, self(), pid)
    :ok = Phoenix.PubSub.subscribe(Sernac.PubSub, Notificaciones.topic(agente_id))

    File.write!(Aprobar.ruta_pendiente(), Jason.encode!(%{mercado: "x", texto: "y"}))

    # El agente primero: si se detuviera la sesión antes, sus últimos Signals llegarían a
    # un agente todavía vivo que intentaría persistir con el dueño del sandbox ya ido.
    on_exit(fn ->
      Sernac.Jido.stop_agent(agente_id)
      Sesion.detener(agente_id)
      File.rm(Aprobar.ruta_pendiente())
    end)

    %{agente_id: agente_id, pid: pid}
  end

  defp presentar(pid, args) do
    usar_emulador(args)
    Jido.AgentServer.call(pid, Signal.new!("presentar", %{}, source: "/test"))
  end

  # Espera una notificación a la pantalla que cumpla una condición, descartando las
  # intermedias: el navegador emite varios eventos por segundo y el orden exacto no es
  # parte del contrato.
  defp esperar_pantalla(condicion, intentos \\ 60) do
    receive do
      %Signal{type: tipo, data: data} ->
        cond do
          tipo != Notificaciones.tipo() -> esperar_pantalla(condicion, intentos - 1)
          condicion.(data) -> data
          true -> esperar_pantalla(condicion, intentos - 1)
        end
    after
      5_000 -> flunk("no llegó ninguna notificación que cumpliera la condición")
    end
  end

  test "presentar no bloquea: devuelve enseguida y el navegador sigue por su cuenta", %{pid: pid} do
    assert {:ok, agente} = presentar(pid, ["--sin-respuesta"])

    assert agente.state.step == :presentando
  end

  test "el avance del navegador llega a la pantalla sin que esta lo pida", %{pid: pid} do
    {:ok, _} = presentar(pid, ["--sin-respuesta"])

    datos = esperar_pantalla(fn d -> d[:progreso] not in [nil, []] end)

    assert Enum.any?(datos[:progreso], &(&1["paso"] == "abrir portal consumidor"))
  end

  test "el folio que devuelve el portal se guarda solo", %{pid: pid} do
    {:ok, _} = presentar(pid, ["--sin-respuesta"])

    datos = esperar_pantalla(fn d -> d[:step] == :listo end)

    assert datos[:folio] == "R2026SINPREGUNTA"
    assert [%{folio: "R2026SINPREGUNTA"}] = Ash.read!(Sernac.Reclamos.Reclamo)
  end

  # Lo que la Fase A no puede anticipar: el formulario pide algo inesperado y el agente lo
  # pregunta con la sesión del portal todavía abierta, en vez de rendirse.
  describe "pregunta en vivo" do
    test "el navegador puede preguntar y la pantalla se entera", %{pid: pid} do
      {:ok, _} = presentar(pid, [])

      datos = esperar_pantalla(fn d -> d[:step] == :pregunta_en_vivo end)

      assert datos[:pregunta_en_vivo]["campo"]["name"] == "medioPago"
    end

    test "la respuesta vuelve al navegador y el recorrido termina bien", %{pid: pid} do
      {:ok, _} = presentar(pid, [])
      esperar_pantalla(fn d -> d[:step] == :pregunta_en_vivo end)

      {:ok, _} =
        Jido.AgentServer.call(
          pid,
          Signal.new!("responder_en_vivo", %{respuesta: "3"}, source: "/test")
        )

      datos = esperar_pantalla(fn d -> d[:step] == :listo end)
      assert datos[:folio] == "R2026W11298159"
    end
  end

  test "sin reclamo aprobado no se abre ningún navegador", %{pid: pid, agente_id: agente_id} do
    File.rm(Aprobar.ruta_pendiente())

    assert {:ok, agente} = presentar(pid, [])

    assert agente.state.error_presentacion =~ "No encontré el reclamo aprobado"
    assert Sesion.whereis(agente_id) == nil
  end
end
