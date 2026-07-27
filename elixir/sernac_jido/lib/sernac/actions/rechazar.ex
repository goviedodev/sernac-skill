defmodule Sernac.Actions.Rechazar do
  @moduledoc """
  El usuario pidió cambios sobre el texto propuesto: vuelve a `draft_text`
  (aquí, a pedir el relato de nuevo) en vez de seguir a la aprobación.
  """
  use Jido.Action,
    name: "rechazar",
    description: "Descarta el texto propuesto y vuelve a pedir el relato"

  @impl true
  def run(_params, _context) do
    {:ok, %{step: :esperando_relato, texto: nil}}
  end
end
