defmodule Mix.Tasks.Sernac.Descubrir do
  @shortdoc "Descubre la estructura real del formulario de reclamos del SERNAC"

  @moduledoc """
  Abre el portal del SERNAC en un navegador visible y anota la estructura real de cada
  pantalla, para poder escribir el llenado del formulario con selectores verificados.

      mix sernac.descubrir
      mix sernac.descubrir --solo "Telecomunicaciones,Cobranzas"
      mix sernac.descubrir --solo "Movistar"

  Hace falta porque el `SKILL.md` marca los selectores del formulario como *"observados
  visualmente, no se verificaron los name/ID exactos"*. Automatizar sobre esos selectores
  sería adivinar, y esto opera sobre un portal del Estado con tu identidad real.

  ## Qué esperar

  El navegador se abre y avanza solo hasta la pantalla de ClaveÚnica. Ahí **se detiene**:
  escribís tu RUT y tu clave vos, en el navegador. La aplicación nunca ve tus
  credenciales. Después sigue solo, sin más pausas: recorre todas las categorías de la
  cuadrícula (o las que pases con `--solo`), inventaria el formulario de cada una y vuelve
  a la cuadrícula para seguir con la próxima.

  Al terminar deja el detalle en `priv/scripts/descubrimiento.json` y capturas de cada
  pantalla en `priv/scripts/capturas/`.
  """

  use Mix.Task

  alias Sernac.Browser.Bridge

  @salida "descubrimiento.json"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.config")
    {:ok, _} = Application.ensure_all_started(:jason)

    categorias = categorias_pedidas(args)
    intro(categorias)

    case Bridge.ejecutar("descubrir.js", List.wrap(categorias)) do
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
        # El script emite JSON útil aunque falle: guarda lo que sí llegó a descubrir.
        guardar(cuerpo)
        resumen(cuerpo)
        Mix.shell().error("\nEl recorrido no se completó. Lo que sí se descubrió quedó guardado.")

      {:error, motivo} ->
        Mix.shell().error("\nNo se pudo completar el descubrimiento: #{inspect(motivo)}")
        exit({:shutdown, 1})
    end
  end

  defp categorias_pedidas(["--solo", csv | _]), do: csv
  defp categorias_pedidas(_args), do: nil

  defp intro(categorias) do
    Mix.shell().info("""

    #{IO.ANSI.bright()}Descubrimiento del portal SERNAC#{IO.ANSI.reset()}

    Se va a abrir un navegador. Tené a mano tu RUT y tu clave de ClaveÚnica:
    las escribís vos, en el navegador — esta aplicación no las ve ni las guarda.

    No se va a enviar ningún reclamo: solo se recorre el portal para anotar
    cómo se llaman los campos del formulario#{si_hay_filtro(categorias)}.
    """)
  end

  defp si_hay_filtro(nil), do: " de cada categoría"
  defp si_hay_filtro(csv), do: " de: #{csv}"

  # Correr esto por SSH es lo normal en este proyecto, y por SSH no hay $DISPLAY. En vez
  # del volcado de Playwright, se explican las tres salidas posibles.
  defp sin_pantalla(cuerpo) do
    Mix.shell().error("""

    #{IO.ANSI.bright()}No hay dónde abrir el navegador#{IO.ANSI.reset()}

    #{cuerpo["detalle"]}

    Tres formas de resolverlo, según dónde estés sentado:

      1. Conectate por SSH reenviando la pantalla, y la ventana aparece en
         la máquina desde la que te conectás:

             ssh -X #{System.get_env("USER") || "usuario"}@<host>
             cd #{File.cwd!()} && mix sernac.descubrir

      2. Si estás frente a esta máquina, mandá la ventana a su monitor:

             DISPLAY=:0 mix sernac.descubrir

         (si :0 no funciona, probá DISPLAY=:1)

      3. Abrí una terminal directamente en el escritorio de esta máquina
         y corré ahí `mix sernac.descubrir`, sin más.

    No sirve poner headless: el navegador tiene que ser visible para que
    escribas tu RUT y tu clave — la aplicación nunca las recibe.
    """)
  end

  defp guardar(resultado) do
    ruta = Path.join(Bridge.directorio_scripts(), @salida)
    File.write!(ruta, Jason.encode!(resultado, pretty: true))
    Mix.shell().info("\nDetalle completo: #{ruta}")
  end

  defp resumen(%{"pantallas" => %{"formularios" => formularios}} = resultado)
       when map_size(formularios) > 0 do
    pasos(resultado)

    Mix.shell().info("\n#{IO.ANSI.bright()}Campos reales por categoría#{IO.ANSI.reset()}\n")

    Enum.each(formularios, fn
      {categoria, %{"campos" => campos}} when campos != [] ->
        Mix.shell().info("\n#{IO.ANSI.bright()}— #{categoria} —#{IO.ANSI.reset()}")
        Enum.each(campos, &campo/1)

      {categoria, _sin_campos} ->
        Mix.shell().info("\n— #{categoria} — no se llegó a inventariar (revisá las capturas)")
    end)

    Mix.shell().info("""

    Con esto ya se puede escribir el llenado del formulario con selectores ciertos,
    en vez de los tentativos que trae el SKILL.md.
    """)
  end

  defp resumen(%{"pantallas" => _pantallas} = resultado) do
    pasos(resultado)
    Mix.shell().info("\nNo se llegó a inventariar ninguna categoría. Revisá las capturas.")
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

  defp campo(campo) do
    obligatorio = if campo["required"], do: " *", else: ""
    etiqueta = campo["etiqueta"] || campo["placeholder"] || "(sin etiqueta)"

    Mix.shell().info("  #{selector_de(campo)}#{obligatorio}")
    Mix.shell().info("      #{etiqueta}  ·  tipo: #{campo["type"] || campo["tag"]}")
    opciones(campo["opciones"])
  end

  defp selector_de(%{"name" => name, "tag" => tag}) when is_binary(name) and name != "",
    do: ~s|#{tag}[name="#{name}"]|

  defp selector_de(%{"id" => id}) when is_binary(id) and id != "", do: "##{id}"
  defp selector_de(_campo), do: "(sin name ni id — hará falta otro criterio)"

  defp opciones(nil), do: :ok
  defp opciones([]), do: :ok

  defp opciones(opciones) do
    muestra = opciones |> Enum.take(4) |> Enum.map_join(", ", & &1["texto"])
    Mix.shell().info("      opciones: #{muestra}…")
  end
end
