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

  # Los mismos 6 mercados reales de la cuadrícula del portal, confirmados con su HTML —
  # ver MERCADOS en priv/scripts/portal.js (mantener ambas listas sincronizadas a mano).
  # No es un campo obligatorio (no está en @campos): es una sugerencia opcional que se
  # muestra en :para_presentar para ayudar a elegir la tarjeta correcta, nunca una
  # certeza — la persona sigue siendo quien confirma la categoría en el portal.
  @mercados [
    {"No me hostiguen cobranzas",
     "Ej: cuando le hostigan por una deuda ya pagada, que es de otra persona, que ya fue " <>
       "notificada judicialmente o se encuentra en la Superintendencia de Insolvencia y Reemprendimiento."},
    {"Telecomunicaciones", "Ej: telefonía fija, móvil, internet, TV cable, etc."},
    {"Tarjetas, créditos, seguros, etc.",
     "Ej: bancos, tarjetas bancarias, cajas de compensación, seguros, etc."},
    {"Comercio, tiendas, supermercados",
     "Ej: grandes tiendas, minimercados, hipermercados, comercio en general."},
    {"Servicios básicos", "Ej: empresas de electricidad, agua, gas."},
    {"Otros", "Ej: instituciones de educación, empresas de entretención, turismo, etc."}
  ]

  @extract_schema [
    empresa: [type: :string, doc: "Nombre de la empresa reclamada"],
    producto: [type: :string, doc: "Producto o servicio involucrado"],
    fecha: [type: :string, doc: "Fecha del incidente, como texto libre"],
    descripcion: [type: :string, doc: "Descripción del problema"],
    solicitud: [type: :string, doc: "Qué solución pide el usuario"],
    monto: [type: :integer, doc: "Monto en pesos chilenos involucrado, 0 si no aplica"],
    mercado: [
      type: :string,
      doc:
        "La categoría del portal SERNAC que mejor calza, EXACTAMENTE una de: " <>
          Enum.map_join(@mercados, " | ", &elem(&1, 0)) <> ". Vacío si no está claro."
    ]
  ]

  @opcion_schema [
    valor: [
      type: :string,
      doc: "El identificador EXACTO de la opción elegida, o vacío si ninguna corresponde"
    ]
  ]

  @doc "Los campos que debe tener un reclamo completo, en el orden en que se piden."
  def campos, do: @campos

  @doc "Las etiquetas válidas de mercado del portal SERNAC, en el orden real de la cuadrícula."
  def mercados, do: Enum.map(@mercados, &elem(&1, 0))

  @doc false
  def client, do: Application.get_env(:sernac_jido, :llm_client, __MODULE__)

  @impl true
  def extract_reclamo_data(relato, datos_previos) do
    prompt = """
    Sos un asistente que ayuda a preparar un reclamo formal ante el SERNAC (Chile).
    Extraé los siguientes datos del relato del usuario. Si un dato no se menciona,
    dejalo como null — no inventes información que no esté en el relato.

    Además, elegí a cuál de estas categorías del portal SERNAC pertenece el reclamo
    (usá el nombre EXACTO tal cual aparece acá, o dejalo vacío si no está claro):

    #{Enum.map_join(@mercados, "\n", fn {etiqueta, ejemplo} -> "- #{etiqueta}: #{ejemplo}" end)}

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
      |> Map.put(:mercado, normalizar_mercado(Map.get(object, "mercado")))

    Map.merge(nuevo, datos_previos, fn _campo, nuevo_valor, previo ->
      if vacio?(previo), do: nuevo_valor, else: previo
    end)
  end

  defp limpiar(valor) when valor in [nil, "", "null"], do: nil
  defp limpiar(valor), do: valor

  # El modelo puede desviarse un poco de la lista (mayúsculas, espacios) aunque el prompt
  # pida el nombre exacto — se compara sin distinguir mayúsculas/espacios, y si no matchea
  # ninguna etiqueta conocida se descarta a nil en vez de quedarse con un valor inventado.
  defp normalizar_mercado(valor) when valor in [nil, "", "null"], do: nil

  defp normalizar_mercado(valor) do
    buscado = valor |> to_string() |> String.trim() |> String.downcase()

    Enum.find_value(@mercados, fn {etiqueta, _ejemplo} ->
      if String.downcase(etiqueta) == buscado, do: etiqueta
    end)
  end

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

  @impl true
  def mapear_opcion(respuesta, campo) do
    opciones = campo["opciones"] || []

    prompt = """
    Una persona está completando un formulario de reclamo del SERNAC (Chile). El campo se
    llama "#{campo["etiqueta"]}" y solo acepta una de estas opciones:

    #{Enum.map_join(opciones, "\n", fn o -> "- #{o["valor"]}: #{o["texto"]}" end)}

    La persona respondió:
    \"\"\"
    #{respuesta}
    \"\"\"

    Devolvé el identificador (la parte antes de los dos puntos) de la opción que mejor
    represente su respuesta. Si ninguna corresponde razonablemente, devolvé vacío — es
    preferible volver a preguntarle antes que elegir una opción equivocada, porque esto
    queda registrado en un trámite legal a su nombre.
    """

    Logger.info("Sernac.LLM: llamando a #{@model} (mapear_opcion: #{campo["etiqueta"]})...")
    inicio = System.monotonic_time(:millisecond)

    with {:ok, response} <- ReqLLM.generate_object(@model, prompt, @opcion_schema),
         {:ok, object} <- ReqLLM.Response.unwrap_object(response) do
      log_respuesta_ok(response, inicio)
      validar_opcion(Map.get(object, "valor"), opciones)
    else
      {:error, reason} = error ->
        log_respuesta_error(reason, inicio)
        error
    end
  end

  # El modelo puede devolver algo que no está en la lista (alucinación, o el string "null"
  # cuando no encontró ninguna). Solo se acepta un identificador que exista de verdad.
  defp validar_opcion(valor, opciones) when is_binary(valor) do
    limpio = String.trim(valor)

    if Enum.any?(opciones, &(&1["valor"] == limpio)),
      do: {:ok, limpio},
      else: {:error, :sin_opcion_equivalente}
  end

  defp validar_opcion(_valor, _opciones), do: {:error, :sin_opcion_equivalente}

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
