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
      mercado: nil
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
end
