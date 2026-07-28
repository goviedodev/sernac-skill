defmodule Mix.Tasks.Sernac.Presentar do
  @shortdoc "Presenta de verdad el reclamo ya aprobado en el portal del SERNAC"

  @moduledoc """
  Toma el reclamo que ya aprobaste en la conversación web (queda en
  `priv/scripts/reclamo_pendiente.json`, escrito por `Sernac.Actions.Aprobar` al
  aprobar el borrador) y lo presenta de verdad en el portal: abre el navegador, vos
  hacés login con tu ClaveÚnica, y desde ahí en adelante el script sigue solo — elige la
  categoría, llena el formulario con el texto que ya aprobaste, y clickea "Enviar".

  A diferencia de `mix sernac.experimento_llenado`, esto SÍ envía el reclamo. No es un
  experimento.

      mix sernac.presentar
      mix sernac.presentar ruta/a/otro-reclamo.json

  ## Qué esperar

  Igual que los otros comandos de `Sernac.Browser.Bridge`: el navegador se abre, llega
  hasta ClaveÚnica y se detiene ahí. Escribís tu RUT y tu clave vos, en el navegador —
  esta aplicación no las ve ni las guarda. Resolvé el captcha o el 2FA si aparecen.
  Después el script sigue solo hasta enviar el formulario.

  Si SERNAC devuelve el folio en pantalla, este comando lo guarda automáticamente (el
  mismo `Sernac.Reclamos.Reclamo` que usa `Sernac.Actions.RegistrarFolio`) — no hace
  falta volver a la conversación web a pegarlo.
  """

  use Mix.Task

  alias Sernac.Actions.Aprobar
  alias Sernac.Browser.Bridge
  alias Sernac.Reclamos.Reclamo

  @salida "reclamo_presentado.json"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.config")
    {:ok, _} = Application.ensure_all_started(:jason)
    {:ok, _} = Application.ensure_all_started(:postgrex)
    {:ok, _} = Application.ensure_all_started(:ecto_sql)
    {:ok, _} = Sernac.Repo.start_link()

    ruta = ruta_entrada(args)

    if File.exists?(ruta) do
      intro(ruta)
      presentar(ruta)
    else
      Mix.shell().error("""

      No encontré "#{ruta}".

      Este comando espera el reclamo que ya aprobaste en la conversación web: entrá a
      http://localhost:4000, redactá el reclamo y aprobá el borrador, y volvé a correr
      esto.
      """)

      exit({:shutdown, 1})
    end
  end

  defp ruta_entrada([ruta | _]) when is_binary(ruta) and ruta != "", do: ruta
  defp ruta_entrada(_args), do: Aprobar.ruta_pendiente()

  defp presentar(ruta) do
    case Bridge.ejecutar("submit_reclamo.js", [ruta]) do
      {:ok, %{"folio" => folio} = resultado} when is_binary(folio) ->
        guardar(resultado)
        resumen(resultado)
        persistir_folio(folio)

      # No se clickeó "Enviar": faltaban campos obligatorios sin dato en la conversación
      # (ver CAMPOS_OBLIGATORIOS_SIN_DATO en submit_reclamo.js). Distinto de un envío real
      # sin folio legible — acá no se envió nada todavía.
      {:ok, %{"pendientes" => pendientes} = resultado}
      when is_list(pendientes) and pendientes != [] ->
        guardar(resultado)
        resumen(resultado)

        Mix.shell().error("""

        No se envió: faltaban #{length(pendientes)} campo(s) obligatorio(s) sin dato en la \
        conversación (#{Enum.join(pendientes, ", ")}).

        Completalos vos en el navegador (quedó abierto un rato para eso) y enviá cuando \
        estés listo. Si ya se cerró, corré este comando de nuevo.
        """)

      {:ok, resultado} ->
        guardar(resultado)
        resumen(resultado)

        Mix.shell().error(
          "\nSe envió pero no se pudo leer el folio automáticamente. Revisá la captura de confirmación."
        )

      {:error, {:faltan_dependencias, mensaje}} ->
        Mix.shell().error("\n" <> mensaje)
        exit({:shutdown, 1})

      {:error, {:script_fallo, _codigo, %{"motivo" => "sin_pantalla"} = cuerpo}} ->
        sin_pantalla(cuerpo)
        exit({:shutdown, 1})

      {:error, {:script_fallo, _codigo, cuerpo}} when is_map(cuerpo) ->
        guardar(cuerpo)
        resumen(cuerpo)
        Mix.shell().error("\nEl envío no se completó. Lo que sí se registró quedó guardado.")
        exit({:shutdown, 1})

      {:error, motivo} ->
        Mix.shell().error("\nNo se pudo presentar el reclamo: #{inspect(motivo)}")
        exit({:shutdown, 1})
    end
  end

  defp intro(ruta) do
    Mix.shell().info("""

    #{IO.ANSI.bright()}Presentando el reclamo ante el SERNAC#{IO.ANSI.reset()}

    Usando los datos ya aprobados en: #{ruta}

    Se va a abrir un navegador. Tené a mano tu RUT y tu clave de ClaveÚnica: las
    escribís vos, en el navegador — esta aplicación no las ve ni las guarda.

    #{IO.ANSI.bright()}Esto SÍ envía el reclamo de verdad.#{IO.ANSI.reset()} No es un experimento.
    """)
  end

  # Correr esto por SSH es lo normal en este proyecto, y por SSH no hay $DISPLAY. En vez
  # del volcado de Playwright, se explican las tres salidas posibles (ver también
  # Mix.Tasks.Sernac.Descubrir.sin_pantalla/1).
  defp sin_pantalla(cuerpo) do
    Mix.shell().error("""

    #{IO.ANSI.bright()}No hay dónde abrir el navegador#{IO.ANSI.reset()}

    #{cuerpo["detalle"]}

    Ver `mix help sernac.descubrir` para las tres formas de resolverlo (SSH con -X,
    DISPLAY=:0, o una terminal en el escritorio de la máquina).
    """)
  end

  defp guardar(resultado) do
    ruta = Path.join(Bridge.directorio_scripts(), @salida)
    File.write!(ruta, Jason.encode!(resultado, pretty: true))
    Mix.shell().info("\nDetalle completo: #{ruta}")
  end

  defp persistir_folio(folio) do
    Reclamo
    |> Ash.Changeset.for_create(:registrar, %{folio: folio})
    |> Ash.create()
    |> case do
      {:ok, reclamo} ->
        Mix.shell().info(
          "\n#{IO.ANSI.bright()}Folio guardado: #{reclamo.folio}#{IO.ANSI.reset()}"
        )

      {:error, %Ash.Error.Invalid{}} ->
        Mix.shell().info("\nEse folio ya estaba guardado (¿corriste esto dos veces?).")

      {:error, otro} ->
        Mix.shell().error(
          "\nEl reclamo se envió pero no se pudo guardar el folio acá: #{inspect(otro)}. " <>
            "Guardalo a mano desde la conversación web."
        )
    end
  end

  defp resumen(resultado) do
    pasos(resultado)

    tocados = resultado["tocados"] || []
    saltados = resultado["saltados"] || []

    Mix.shell().info("""

    #{IO.ANSI.bright()}Campos#{IO.ANSI.reset()}
      llenados: #{length(tocados)}  ·  saltados: #{length(saltados)}
    """)
  end

  defp pasos(%{"pasos" => pasos}) when is_list(pasos) do
    Mix.shell().info("\n#{IO.ANSI.bright()}Recorrido#{IO.ANSI.reset()}\n")

    Enum.each(pasos, fn paso ->
      marca = if paso["estado"] == "ok", do: "  ✓", else: "  ✗"
      detalle = if paso["detalle"], do: " — #{paso["detalle"]}", else: ""
      Mix.shell().info("#{marca} #{paso["paso"]}#{detalle}")
    end)
  end

  defp pasos(_resultado), do: :ok
end
