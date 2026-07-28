defmodule Mix.Tasks.Sernac.Schema do
  @shortdoc "Destila el descubrimiento del portal a un schema de formulario versionable"

  @moduledoc """
  Convierte `priv/scripts/descubrimiento.json` (la salida cruda de `mix sernac.descubrir`)
  en un schema por mercado bajo `priv/formularios/`, que sí se commitea al repo.

      mix sernac.schema

  ## Por qué existe este paso

  El descubrimiento crudo **no se puede versionar**: pesa ~76 KB y arrastra datos de la
  sesión real de quien lo corrió (URLs con JWT que incluyen su nombre y correo, rutas a
  capturas de pantalla del portal ya logueado). Por eso está en `.gitignore`.

  Lo que sí interesa conservar es la *estructura* del formulario —qué campos pide, cómo se
  llaman, qué opciones acepta cada select, cuáles son obligatorios— que son ~9 KB sin nada
  personal. Eso es lo que produce esta tarea: el contrato del formulario, revisable en un
  diff cuando SERNAC lo cambie.

  De ese schema sale la lista de preguntas que `Sernac.Formularios` le hace a la persona
  antes de presentar el reclamo.

  ## Sobre "obligatorio"

  El portal **no usa el atributo `required` de HTML**: marca los campos obligatorios con un
  asterisco en la etiqueta visible. Así que eso es lo que se detecta acá.
  """

  use Mix.Task

  alias Sernac.Browser.Bridge
  alias Sernac.Formularios

  @entrada "descubrimiento.json"

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.config")
    {:ok, _} = Application.ensure_all_started(:jason)

    ruta = Path.join(Bridge.directorio_scripts(), @entrada)

    if File.exists?(ruta) do
      ruta |> leer!() |> destilar_todos()
    else
      Mix.shell().error("""

      No encontré "#{ruta}".

      Ese archivo lo genera `mix sernac.descubrir`, que recorre el portal real y anota la
      estructura de cada formulario. Corré eso primero.
      """)

      exit({:shutdown, 1})
    end
  end

  defp leer!(ruta), do: ruta |> File.read!() |> Jason.decode!()

  defp destilar_todos(%{"pantallas" => %{"formularios" => formularios}})
       when map_size(formularios) > 0 do
    File.mkdir_p!(Formularios.directorio())

    Enum.each(formularios, fn {mercado, datos} -> destilar(mercado, datos) end)

    Mix.shell().info("""

    Listo. Estos archivos SÍ se commitean: son el contrato del formulario, sin datos de
    tu sesión. Revisá el diff antes de commitear si ya existían.
    """)
  end

  defp destilar_todos(_sin_formularios) do
    Mix.shell().error("""

    El descubrimiento no trae ningún formulario. Volvé a correr `mix sernac.descubrir` y
    fijate que llegue a abrir al menos una categoría.
    """)

    exit({:shutdown, 1})
  end

  defp destilar(mercado, %{"campos" => campos} = datos) when campos != [] do
    schema = %{
      "mercado" => mercado,
      "etiqueta" => datos["etiqueta"] || mercado,
      "campos" => Enum.map(campos, &campo/1)
    }

    ruta = Formularios.ruta(mercado)
    File.write!(ruta, Jason.encode!(schema, pretty: true))

    obligatorios = Enum.count(schema["campos"], & &1["obligatorio"])

    Mix.shell().info(
      "  #{mercado}: #{length(campos)} campos (#{obligatorios} obligatorios) → #{ruta}"
    )
  end

  defp destilar(mercado, _sin_campos) do
    Mix.shell().info("  #{mercado}: sin campos inventariados, se omite")
  end

  defp campo(campo) do
    etiqueta = limpiar(campo["etiqueta"] || campo["placeholder"])

    %{
      "name" => campo["name"],
      "id" => campo["id"],
      "tag" => campo["tag"],
      "type" => campo["type"],
      "etiqueta" => sin_asterisco(etiqueta),
      "obligatorio" => obligatorio?(etiqueta),
      "opciones" => opciones(campo["opciones"])
    }
  end

  # Las etiquetas del portal vienen con saltos de línea y sangría del HTML.
  defp limpiar(nil), do: nil
  defp limpiar(texto), do: texto |> String.replace(~r/\s+/, " ") |> String.trim()

  defp obligatorio?(nil), do: false
  defp obligatorio?(etiqueta), do: String.contains?(etiqueta, "*")

  defp sin_asterisco(nil), do: nil
  defp sin_asterisco(etiqueta), do: etiqueta |> String.replace("*", "") |> String.trim()

  defp opciones(nil), do: []

  defp opciones(opciones) do
    opciones
    |> Enum.reject(&descartable?/1)
    |> Enum.map(&%{"valor" => &1["value"], "texto" => limpiar(&1["texto"])})
  end

  # El placeholder del select ("- Seleccione -", value vacío) no es una opción elegible.
  # Las de "contingencia" el propio portal las marca "(no usar)".
  defp descartable?(%{"value" => valor}) when valor in [nil, ""], do: true
  defp descartable?(%{"texto" => texto}), do: String.contains?(texto || "", "no usar")
  defp descartable?(_opcion), do: false
end
