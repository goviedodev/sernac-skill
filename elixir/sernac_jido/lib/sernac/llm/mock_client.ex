defmodule Sernac.LLM.MockClient do
  @moduledoc """
  Implementación determinística de `Sernac.LLM.Client` para tests y desarrollo sin
  `ANTHROPIC_API_KEY`. Configurada como default en `config/test.exs`.

  "Extrae" datos con una heurística simple (no usa ningún modelo) y arma un texto de
  reclamo genérico a partir de los datos ya recolectados.
  """

  @behaviour Sernac.LLM.Client

  @impl true
  def extract_reclamo_data(relato, datos_previos) do
    extraido = %{
      empresa: nil,
      producto: nil,
      fecha: nil,
      descripcion: relato,
      solicitud: nil,
      monto: nil,
      # Clasificar el mercado requiere un modelo de verdad, así que el mock no lo intenta.
      # Se deja configurable para que un test pueda elegir si el flujo entra o no al tramo
      # de preguntas del formulario (que depende de haber identificado el mercado).
      mercado: Application.get_env(:sernac_jido, :mock_mercado)
    }

    {:ok,
     Map.merge(extraido, datos_previos, fn _campo, nuevo, previo ->
       if previo in [nil, ""], do: nuevo, else: previo
     end)}
  end

  @impl true
  def draft_text(datos) do
    {:ok,
     "Reclamo contra #{datos[:empresa]} por el producto/servicio #{datos[:producto]}. " <>
       "#{datos[:descripcion]} Solicito: #{datos[:solicitud]}."}
  end

  @doc """
  "Mapea" una respuesta libre a una opción buscando coincidencia de texto, sin modelo.

  Alcanza para ejercitar el flujo (`Sernac.Actions.ResponderCampoPortal`) de punta a punta:
  responder "efectivo" elige la opción *Efectivo*, y algo sin relación devuelve error, que
  es el caso en que el agente tiene que volver a preguntar.
  """
  @impl true
  def mapear_opcion(respuesta, campo) do
    buscado = normalizar(respuesta)

    campo["opciones"]
    |> List.wrap()
    |> Enum.find(fn opcion ->
      texto = normalizar(opcion["texto"])

      texto != "" and buscado != "" and
        (String.contains?(texto, buscado) or String.contains?(buscado, texto))
    end)
    |> case do
      %{"valor" => valor} -> {:ok, valor}
      nil -> {:error, :sin_opcion_equivalente}
    end
  end

  defp normalizar(texto) do
    texto
    |> to_string()
    |> String.normalize(:nfd)
    |> String.replace(~r/[^a-zA-Z0-9\s]/u, "")
    |> String.downcase()
    |> String.trim()
  end
end
