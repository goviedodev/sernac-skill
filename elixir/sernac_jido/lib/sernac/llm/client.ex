defmodule Sernac.LLM.Client do
  @moduledoc """
  Contrato que implementan `Sernac.LLM` (real, vía `req_llm`/Claude) y
  `Sernac.LLM.MockClient` (usado en `:test`, ver `config/test.exs`).
  """

  @callback extract_reclamo_data(relato :: String.t(), datos_previos :: map()) ::
              {:ok, map()} | {:error, term()}

  @callback draft_text(datos :: map()) :: {:ok, String.t()} | {:error, term()}
end
