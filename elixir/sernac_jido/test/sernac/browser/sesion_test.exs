defmodule Sernac.Browser.SesionTest do
  @moduledoc """
  Ejercita el lado Elixir del canal contra `priv/scripts/eco_canal.js`, que emite la misma
  secuencia que un recorrido real pero sin abrir ningún navegador ni tocar el portal. Por
  eso corre en milisegundos y sin el tag `:browser`.

  En vez de un Agent de verdad se le pasa el pid del propio test como `agente_pid`:
  `Jido.AgentServer.cast/2` termina en un `GenServer.cast`, así que los Signals llegan acá
  como mensajes normales y se pueden esperar con `assert_receive`.
  """
  use ExUnit.Case, async: true

  alias Jido.Signal
  alias Sernac.Browser.Sesion

  defp iniciar_sesion(args \\ []) do
    agente_id = "test-sesion-#{System.unique_integer([:positive])}"

    {:ok, pid} =
      Sesion.start_link(
        agente_id: agente_id,
        destino: self(),
        script: "eco_canal.js",
        args: args
      )

    %{agente_id: agente_id, pid: pid}
  end

  # Los Signals viajan como `{:"$gen_cast", {:signal, %Signal{}}}` hasta el AgentServer.
  defmacrop assert_signal(tipo) do
    quote do
      assert_receive {:"$gen_cast", {:signal, %Signal{type: unquote(tipo)} = signal}}, 5_000
      signal
    end
  end

  test "traduce cada línea del canal a un Signal para el agente" do
    iniciar_sesion(["--sin-respuesta"])

    assert %{data: %{paso: "abrir portal consumidor"}} = assert_signal("portal.progreso")
  end

  # El login es la pausa más larga y la única que depende de la persona: sin este aviso, la
  # web se vería congelada varios minutos.
  test "avisa cuando el navegador queda esperando a la persona" do
    iniciar_sesion(["--sin-respuesta"])

    assert_signal("portal.progreso")
    assert %{data: %{motivo: "login"}} = assert_signal("portal.progreso")
  end

  test "el resultado final llega como su propio Signal" do
    iniciar_sesion(["--sin-respuesta"])

    for _ <- 1..3, do: assert_signal("portal.progreso")

    assert %{data: %{ok: true, folio: "R2026SINPREGUNTA"}} = assert_signal("portal.resultado")
  end

  test "avisa cuando el navegador terminó" do
    iniciar_sesion(["--sin-respuesta"])

    assert %{data: %{status: 0}} = assert_signal("portal.terminado")
  end

  describe "preguntas en vivo" do
    test "una pregunta del navegador llega con su campo y su id" do
      iniciar_sesion()

      pregunta = assert_signal("portal.pregunta")

      assert pregunta.data[:id] == 1
      assert pregunta.data[:campo]["name"] == "medioPago"
      assert length(pregunta.data[:campo]["opciones"]) == 2
    end

    # El ciclo completo: el navegador pregunta, la persona contesta en la web, y el
    # navegador sigue con ese dato — todo sin cerrar la sesión del portal.
    test "responder desvía la respuesta al navegador y el recorrido continúa" do
      %{agente_id: agente_id} = iniciar_sesion()

      pregunta = assert_signal("portal.pregunta")
      :ok = Sesion.responder(agente_id, pregunta.data[:id], "3")

      # El script confirma con un paso que lleva el valor recibido; antes de él siguen en
      # la cola los progresos del recorrido previo a la pregunta.
      assert %{data: %{valor: "3"}} = esperar_progreso_con(:valor)
      assert %{data: %{folio: "R2026W11298159"}} = assert_signal("portal.resultado")
    end

    defp esperar_progreso_con(clave) do
      señal = assert_signal("portal.progreso")
      if Map.has_key?(señal.data, clave), do: señal, else: esperar_progreso_con(clave)
    end

    test "responder sin sesión no revienta" do
      assert Sesion.responder("agente-que-no-existe", 1, "3") == {:error, :sin_sesion}
    end
  end

  describe "registro" do
    test "se ubica por el id de su agente" do
      %{agente_id: agente_id, pid: pid} = iniciar_sesion(["--sin-respuesta"])

      assert Sesion.whereis(agente_id) == pid
    end

    test "sin sesión corriendo devuelve nil" do
      assert Sesion.whereis("agente-que-no-existe") == nil
    end
  end
end
