defmodule Sernac.Actions.ResponderDato do
  @moduledoc """
  El usuario está respondiendo una pregunta puntual (`campo_pendiente`) porque faltaba
  un dato para completar el reclamo. Guarda esa respuesta y vuelve a decidir el próximo
  paso (pedir el siguiente dato que falte, o redactar si ya está todo).
  """
  use Jido.Action,
    name: "responder_dato",
    description: "Guarda la respuesta a un dato puntual y sigue el flujo de recolección",
    schema: [
      respuesta: [type: :string, required: true]
    ]

  alias Sernac.Actions.RecibirRelato

  @impl true
  def run(%{respuesta: respuesta}, context) do
    state = context.state
    campo = String.to_existing_atom(state.campo_pendiente)
    datos = Map.put(state.datos || %{}, campo, coercionar(campo, respuesta))

    RecibirRelato.avanzar(datos)
  end

  defp coercionar(:monto, valor) do
    case Integer.parse(String.trim(valor)) do
      {monto, _resto} -> monto
      :error -> 0
    end
  end

  defp coercionar(_campo, valor), do: valor
end
