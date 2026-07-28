defmodule Mix.Tasks.Sernac.ExperimentoLlenado do
  @shortdoc "Experimento: ¿SERNAC detecta que el formulario se llenó con un script?"

  @moduledoc """
  Después de un login humano real con ClaveÚnica, llena con datos de prueba el
  formulario de UNA categoría y anota qué reaccionó el portal — sin enviar nada.

      mix sernac.experimento_llenado "Telecomunicaciones"

  Existe para responder algo que no se puede resolver razonando: si el login lo hace la
  persona (ver `Sernac.Browser.Bridge` y `priv/scripts/descubrir.js`), ¿el portal igual
  nota que lo que sigue —completar y potencialmente enviar el formulario— lo hace un
  script? Ver `elixir/ARCHITECTURE.md`, sección "Experimento: detección de bot post-login".

  ## Qué NO hace

  Este comando **nunca clickea el botón de enviar**. Llena los campos vacíos con datos
  claramente marcados como prueba (`*** PRUEBA AUTOMATIZADA — NO ES UN RECLAMO REAL ***`),
  reporta qué encontró (¿apareció un captcha nuevo? ¿el botón de envío quedó habilitado?
  ¿hay algún mensaje de bloqueo?), y deja el navegador abierto un par de minutos para que
  lo revises vos. Enviar el reclamo de prueba de verdad —o no— es una decisión tuya, con
  un clic tuyo, no de este script.

  ## Qué esperar

  Igual que `mix sernac.descubrir`: el navegador se abre, llega hasta ClaveÚnica y se
  detiene ahí. Escribís tu RUT y tu clave vos, en el navegador — esta aplicación no las
  ve ni las guarda. Después sigue solo hasta el formulario de la categoría pedida.

  Al terminar deja el detalle en `priv/scripts/experimento_llenado.json` y capturas en
  `priv/scripts/capturas/`.
  """

  use Mix.Task

  alias Sernac.Browser.Bridge

  @salida "experimento_llenado.json"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.config")
    {:ok, _} = Application.ensure_all_started(:jason)

    case categoria_pedida(args) do
      nil ->
        Mix.shell().error("""

        Hace falta el nombre de una categoría, por ejemplo:

            mix sernac.experimento_llenado "Telecomunicaciones"
        """)

        exit({:shutdown, 1})

      categoria ->
        intro(categoria)

        case Bridge.ejecutar("fill_form.js", [categoria]) do
          {:ok, resultado} ->
            guardar(resultado)
            resumen(resultado)

          {:error, {:faltan_dependencias, mensaje}} ->
            Mix.shell().error("\n" <> mensaje)
            exit({:shutdown, 1})

          {:error, {:script_fallo, _codigo, %{"motivo" => "sin_pantalla"} = cuerpo}} ->
            sin_pantalla(cuerpo)
            exit({:shutdown, 1})

          {:error, {:script_fallo, _codigo, cuerpo}} when is_map(cuerpo) ->
            guardar(cuerpo)
            resumen(cuerpo)

            Mix.shell().error(
              "\nEl experimento no se completó. Lo que sí se registró quedó guardado."
            )

          {:error, motivo} ->
            Mix.shell().error("\nNo se pudo completar el experimento: #{inspect(motivo)}")
            exit({:shutdown, 1})
        end
    end
  end

  defp categoria_pedida([csv | _]) when is_binary(csv) and csv != "", do: csv
  defp categoria_pedida(_args), do: nil

  defp intro(categoria) do
    Mix.shell().info("""

    #{IO.ANSI.bright()}Experimento de llenado — #{categoria}#{IO.ANSI.reset()}

    Se va a abrir un navegador. Tené a mano tu RUT y tu clave de ClaveÚnica: las
    escribís vos, en el navegador — esta aplicación no las ve ni las guarda.

    Después del login, el script llena el formulario con datos de PRUEBA bien marcados
    como tales, pero #{IO.ANSI.bright()}no clickea enviar#{IO.ANSI.reset()}. Vas a poder
    revisar el navegador vos antes de que se cierre.
    """)
  end

  # Correr esto por SSH es lo normal en este proyecto, y por SSH no hay $DISPLAY. En vez
  # del volcado de Playwright, se explican las tres salidas posibles.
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

  defp resumen(%{"senales" => senales} = resultado) do
    pasos(resultado)

    Mix.shell().info("""

    #{IO.ANSI.bright()}Campos#{IO.ANSI.reset()}
      llenados: #{length(resultado["tocados"] || [])}  ·  saltados: #{length(resultado["saltados"] || [])}

    #{IO.ANSI.bright()}Señales observadas (nada de esto se clickeó)#{IO.ANSI.reset()}
      Botón de envío visible: #{senales["hayBotonEnviar"]} ("#{senales["botonEnviarTexto"] || "—"}")
      Botón de envío habilitado: #{senales["botonEnviarHabilitado"]}
      Elementos de captcha en pantalla: #{senales["hayCaptcha"]}
      Texto sugiere bloqueo/sospecha: #{senales["posibleBloqueo"]}

    Nada de esto se envió. Si querés probar el envío real, hacelo vos con un clic en el
    navegador (si ya se cerró, corré el comando de nuevo).
    """)
  end

  defp resumen(resultado), do: pasos(resultado)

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
