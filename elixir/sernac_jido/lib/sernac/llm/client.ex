defmodule Sernac.LLM.Client do
  @moduledoc """
  Contrato que implementan `Sernac.LLM` (real, vía `req_llm`/Claude) y
  `Sernac.LLM.MockClient` (usado en `:test`, ver `config/test.exs`).
  """

  @callback extract_reclamo_data(relato :: String.t(), datos_previos :: map()) ::
              {:ok, map()} | {:error, term()}

  @callback draft_text(datos :: map()) :: {:ok, String.t()} | {:error, term()}

  @doc """
  Traduce una respuesta en lenguaje natural al valor exacto que acepta un campo del portal.

  Los campos de lista cerrada del formulario SERNAC ("¿Qué medio de pago utilizó?" tiene 12
  opciones fijas) no aceptan lo que la persona realmente dice: contesta "con la tarjeta del
  banco" y hay que mandar `"3"`. `campo` es un campo del schema de `Sernac.Formularios`,
  con sus `"opciones"` reales.

  Devuelve `{:error, _}` si no hay ninguna opción razonable — nunca una al azar.
  """
  @callback mapear_opcion(respuesta :: String.t(), campo :: map()) ::
              {:ok, String.t()} | {:error, term()}
end
