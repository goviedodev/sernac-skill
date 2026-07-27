defmodule Sernac.Reclamos.ReclamoTest do
  use Sernac.DataCase, async: true

  alias Sernac.Reclamos.Reclamo

  defp registrar(folio) do
    Reclamo
    |> Ash.Changeset.for_create(:registrar, %{folio: folio})
    |> Ash.create()
  end

  test "persiste el folio entregado por SERNAC" do
    assert {:ok, reclamo} = registrar("R2026W11298159")
    assert reclamo.folio == "R2026W11298159"
    assert reclamo.id
    assert reclamo.inserted_at
  end

  test "no persiste el mismo folio dos veces" do
    assert {:ok, _reclamo} = registrar("R2026W99999999")
    assert {:error, %Ash.Error.Invalid{}} = registrar("R2026W99999999")
  end

  test "requiere un folio" do
    assert {:error, %Ash.Error.Invalid{}} =
             Reclamo |> Ash.Changeset.for_create(:registrar, %{}) |> Ash.create()
  end

  test "read lista los folios registrados" do
    {:ok, _} = registrar("R2026W11111111")
    {:ok, _} = registrar("R2026W22222222")

    folios = Reclamo |> Ash.read!() |> Enum.map(& &1.folio)

    assert "R2026W11111111" in folios
    assert "R2026W22222222" in folios
  end
end
