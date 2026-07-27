defmodule Sernac.Actions.AprobarTest do
  use Sernac.DataCase, async: true

  alias Sernac.Actions.Aprobar
  alias Sernac.Reclamos.Reclamo

  test "deja el reclamo listo para que la persona lo presente" do
    assert {:ok, %{step: :para_presentar}} = Aprobar.run(%{}, %{})
  end

  # Presentar el reclamo requiere la ClaveÚnica de la persona, que la aplicación nunca
  # recibe. Aprobar el texto no puede, por lo tanto, dar nada por presentado ni inventar
  # un folio: el folio real llega después, vía Sernac.Actions.RegistrarFolio.
  test "no persiste nada al aprobar" do
    {:ok, _} = Aprobar.run(%{}, %{})

    assert Ash.read!(Reclamo) == []
  end
end
