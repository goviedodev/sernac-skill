defmodule Sernac.LLM do
  @moduledoc """
  Wrapper sobre `req_llm` (el cliente HTTP que usa `jido_ai` por debajo) para las dos
  llamadas al LLM que necesita el flujo conversacional: extraer datos estructurados
  del relato del usuario, y redactar el texto formal del reclamo.

  Usa Google Gemini (`GOOGLE_API_KEY`) en vez de Claude/Anthropic — no hay key de
  Anthropic disponible, pero `req_llm` es agnóstico del proveedor, así que cambiar de
  modelo es solo cambiar `@model` acá.

  Las Actions no llaman a `ReqLLM` directamente: pasan por `Sernac.LLM.client/0`, que en
  `:test` apunta a `Sernac.LLM.MockClient` (ver `config/test.exs`) para no depender de
  red ni de `GOOGLE_API_KEY` al correr `mix test`.
  """

  require Logger

  @behaviour Sernac.LLM.Client

  @model "google:gemini-2.5-flash"

  @campos [:empresa, :producto, :fecha, :descripcion, :solicitud, :monto]

  @extract_schema [
    empresa: [type: :string, doc: "Nombre de la empresa reclamada"],
    producto: [type: :string, doc: "Producto o servicio involucrado"],
    fecha: [type: :string, doc: "Fecha del incidente, como texto libre"],
    descripcion: [type: :string, doc: "Descripción del problema"],
    solicitud: [type: :string, doc: "Qué solución pide el usuario"],
    monto: [type: :integer, doc: "Monto en pesos chilenos involucrado, 0 si no aplica"]
  ]

  @doc "Los campos que debe tener un reclamo completo, en el orden en que se piden."
  def campos, do: @campos

  @doc false
  def client, do: Application.get_env(:sernac_jido, :llm_client, __MODULE__)

  @impl true
  def extract_reclamo_data(relato, datos_previos) do
    prompt = """
    Sos un asistente que ayuda a preparar un reclamo formal ante el SERNAC (Chile).
    Extraé los siguientes datos del relato del usuario. Si un dato no se menciona,
    dejalo como null — no inventes información que no esté en el relato.

    Datos ya conocidos (conservalos si el relato no los contradice): #{inspect(datos_previos)}

    Relato del usuario:
    \"\"\"
    #{relato}
    \"\"\"
    """

    Logger.info("Sernac.LLM: llamando a #{@model} (extract_reclamo_data)...")
    inicio = System.monotonic_time(:millisecond)

    with {:ok, response} <- ReqLLM.generate_object(@model, prompt, @extract_schema),
         {:ok, object} <- ReqLLM.Response.unwrap_object(response) do
      log_respuesta_ok(response, inicio)
      {:ok, normalizar_datos(object, datos_previos)}
    else
      {:error, reason} = error ->
        log_respuesta_error(reason, inicio)
        error
    end
  end

  # El schema no permite `null` real en campos de texto, así que el modelo a veces
  # devuelve el string literal "null" para lo que no encontró — lo tratamos como vacío.
  # Además, el prompt le pide al modelo no pisar los datos ya conocidos, pero no hay
  # que confiar solo en eso: se vuelve a fusionar acá, quedándonos con lo ya conocido
  # cuando no está vacío.
  defp normalizar_datos(object, datos_previos) do
    nuevo =
      for campo <- @campos, into: %{} do
        {campo, limpiar(Map.get(object, Atom.to_string(campo)))}
      end

    Map.merge(nuevo, datos_previos, fn _campo, nuevo_valor, previo ->
      if vacio?(previo), do: nuevo_valor, else: previo
    end)
  end

  defp limpiar(valor) when valor in [nil, "", "null"], do: nil
  defp limpiar(valor), do: valor

  @impl true
  def draft_text(datos) do
    prompt = """
    Redactá el texto formal de un reclamo ante el SERNAC (Chile), en tono firme pero
    respetuoso, listo para enviar. Usá estos datos:

    #{inspect(datos)}

    Devolvé solo el texto del reclamo, sin encabezados ni explicaciones adicionales.
    """

    Logger.info("Sernac.LLM: llamando a #{@model} (draft_text)...")
    inicio = System.monotonic_time(:millisecond)

    case ReqLLM.generate_text(@model, prompt) do
      {:ok, response} ->
        log_respuesta_ok(response, inicio)
        {:ok, ReqLLM.Response.text(response)}

      {:error, reason} = error ->
        log_respuesta_error(reason, inicio)
        error
    end
  end

  defp log_respuesta_ok(response, inicio) do
    duracion_ms = System.monotonic_time(:millisecond) - inicio
    tokens = ReqLLM.Response.usage(response) || %{}

    Logger.info(
      "Sernac.LLM: respuesta de #{@model} en #{duracion_ms}ms " <>
        "(#{tokens[:input_tokens]} in / #{tokens[:output_tokens]} out tokens, " <>
        "costo total #{tokens[:total_cost]})"
    )
  end

  defp log_respuesta_error(reason, inicio) do
    duracion_ms = System.monotonic_time(:millisecond) - inicio

    Logger.error(
      "Sernac.LLM: error llamando a #{@model} tras #{duracion_ms}ms: #{inspect(reason)}"
    )
  end

  @doc "Primer campo requerido que falta en los datos recolectados, o nil si están todos."
  def campo_faltante(datos) do
    Enum.find(@campos, fn campo -> vacio?(Map.get(datos, campo)) end)
  end

  defp vacio?(nil), do: true
  defp vacio?(""), do: true
  defp vacio?(_valor), do: false

  @doc "Pregunta en español para pedirle al usuario un campo específico."
  def pregunta_para(:empresa), do: "¿Cuál es el nombre de la empresa?"
  def pregunta_para(:producto), do: "¿Qué producto o servicio contrataste?"
  def pregunta_para(:fecha), do: "¿Cuándo pasó esto?"
  def pregunta_para(:descripcion), do: "Contame con más detalle qué pasó."
  def pregunta_para(:solicitud), do: "¿Qué solución esperás de la empresa?"
  def pregunta_para(:monto), do: "¿Hay un monto de dinero involucrado? Si no aplica, escribí 0."
end
