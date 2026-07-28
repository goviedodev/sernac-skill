defmodule Sernac.Formularios do
  @moduledoc """
  Decide qué le falta preguntar al agente antes de poder presentar un reclamo.

  La conversación recolecta seis datos del relato (`Sernac.LLM.campos/0`: empresa,
  producto, fecha, descripción, solicitud, monto), pero el formulario real del portal pide
  bastante más — en Telecomunicaciones son 16 campos obligatorios. Los que sobran (medio de
  pago, N° de cliente, cómo se contactó con la empresa…) no aparecen en un relato normal:
  nadie los menciona espontáneamente al contar que le cobraron de más.

  Este módulo compara ambas listas y devuelve la diferencia, que es exactamente lo que hay
  que preguntar. Sin esto, el reclamo llega hasta el portal y recién ahí se descubre que
  falta la mitad de los datos.

  La estructura de cada formulario vive en `priv/formularios/<mercado>.json`, destilada del
  portal real por `mix sernac.schema` (ver esa tarea para por qué no se versiona el
  descubrimiento crudo).
  """

  # Campos del portal cuyo valor sale de lo que la conversación ya recolectó — nunca se
  # preguntan.
  #
  # Se asume que estos `name` son estables entre mercados: el portal es una sola aplicación
  # y reusa el mismo formulario base. Solo está verificado contra Telecomunicaciones; si
  # algún mercado los nombra distinto, sus campos van a aparecer como faltantes (molesto
  # pero no peligroso: se pregunta de más, nunca se inventa un dato).
  @derivables %{
    "nombreEmpresa" => :empresa,
    "fechaHecho" => :fecha,
    "productoServicio" => :producto,
    "solucionHecho" => :solicitud,
    "tramoValorComercial" => :monto,
    # No sale de `datos` sino del reclamo ya redactado y aprobado.
    "situacionHecho" => :texto
  }

  # Campos que la persona no debería tener que responder acá:
  #
  #   * `nombreEmpresaCompleto` lo autocompleta el propio portal al buscar la empresa.
  #   * el resto pertenece al formulario alternativo que aparece solo cuando la empresa no
  #     está en el catálogo de SERNAC — un caso que hoy no se cubre (ver los riesgos en el
  #     plan) y que preguntado por adelantado sería ruido para todos los demás.
  @gestionados_por_el_portal ~w(
    nombreEmpresaCompleto
    nombreEmpresaNueva rutEmpresaNueva regionEmpresaNueva comunaEmpresaNueva
    direccionEmpresaNueva correoEmpresaNueva tel_telefonoEmpresaNueva
  )

  @doc """
  Directorio donde viven los schemas destilados (versionados en el repo).

  Configurable para que los tests apunten a un fixture propio y no dependan del schema
  real del portal, que cambia cuando SERNAC cambia el formulario (ver `config/test.exs`).
  """
  @spec directorio() :: String.t()
  def directorio do
    Application.get_env(
      :sernac_jido,
      :formularios_path,
      Application.app_dir(:sernac_jido, "priv/formularios")
    )
  end

  @doc "Ruta al schema de un mercado, exista o no todavía."
  @spec ruta(String.t()) :: String.t()
  def ruta(mercado), do: Path.join(directorio(), slug(mercado) <> ".json")

  @doc """
  Lista completa de campos del formulario de un mercado, o `[]` si todavía no se descubrió.

  Devolver `[]` es deliberado: un mercado sin schema no debe romper el flujo, solo hace que
  no se pregunte nada por adelantado (y el navegador termine frenando en los obligatorios,
  que es el comportamiento que ya existía).
  """
  @spec campos(String.t() | nil) :: [map()]
  def campos(nil), do: []

  def campos(mercado) do
    ruta = ruta(mercado)

    with true <- File.exists?(ruta),
         {:ok, contenido} <- File.read(ruta),
         {:ok, %{"campos" => campos}} <- Jason.decode(contenido) do
      campos
    else
      _sin_schema -> []
    end
  end

  @doc "Campos que el portal marca como obligatorios (con `*` en la etiqueta)."
  @spec obligatorios(String.t() | nil) :: [map()]
  def obligatorios(mercado), do: mercado |> campos() |> Enum.filter(& &1["obligatorio"])

  @doc """
  Campos obligatorios que hay que preguntarle a la persona: los que no se derivan de la
  conversación, no los completa el portal, y todavía no fueron respondidos.
  """
  @spec faltantes(String.t() | nil, map()) :: [map()]
  def faltantes(mercado, datos_portal \\ %{}) do
    mercado
    |> obligatorios()
    |> Enum.filter(&preguntable?/1)
    |> Enum.reject(&respondido?(&1, datos_portal))
  end

  @doc """
  El próximo campo a preguntar, o `nil` si no falta ninguno.

  Análogo a `Sernac.LLM.campo_faltante/1` pero para el formulario del portal: se pregunta
  de a uno, en el orden en que el formulario los presenta.
  """
  @spec siguiente_faltante(String.t() | nil, map()) :: map() | nil
  def siguiente_faltante(mercado, datos_portal \\ %{}) do
    mercado |> faltantes(datos_portal) |> List.first()
  end

  @doc "Mapa de campo del portal → dato de la conversación del que sale su valor."
  @spec derivables() :: %{String.t() => atom()}
  def derivables, do: @derivables

  defp preguntable?(campo) do
    nombre = clave(campo)

    nombre != nil and
      not Map.has_key?(@derivables, nombre) and
      nombre not in @gestionados_por_el_portal
  end

  defp respondido?(campo, datos_portal) do
    case Map.get(datos_portal || %{}, clave(campo)) do
      nil -> false
      "" -> false
      _valor -> true
    end
  end

  @doc """
  Identificador del campo dentro del formulario.

  Se prefiere `name`, pero varios campos reales del portal solo traen `id` (p. ej.
  "Sucursal"), así que se cae a ese. Es la misma clave con la que `submit_reclamo.js`
  arma su selector.
  """
  @spec clave(map()) :: String.t() | nil
  def clave(%{"name" => name}) when is_binary(name) and name != "", do: name
  def clave(%{"id" => id}) when is_binary(id) and id != "", do: id
  def clave(_campo), do: nil

  @doc ~S(Nombre de archivo estable para un mercado: "Servicios básicos" → "servicios-basicos".)
  @spec slug(String.t()) :: String.t()
  def slug(mercado) do
    mercado
    |> String.normalize(:nfd)
    |> String.replace(~r/[^a-zA-Z0-9\s-]/u, "")
    |> String.downcase()
    |> String.trim()
    |> String.replace(~r/\s+/, "-")
  end
end
