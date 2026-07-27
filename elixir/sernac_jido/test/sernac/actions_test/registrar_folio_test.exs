defmodule Sernac.Actions.RegistrarFolioTest do
  use Sernac.DataCase, async: true

  alias Sernac.Actions.RegistrarFolio
  alias Sernac.Reclamos.Reclamo

  test "persiste el folio que entregó SERNAC" do
    assert {:ok, %{step: :listo, folio: "R2026W11298159"}} =
             RegistrarFolio.run(%{folio: "R2026W11298159"}, %{})

    assert [%Reclamo{folio: "R2026W11298159"}] = Ash.read!(Reclamo)
  end

  test "normaliza espacios y mayúsculas" do
    assert {:ok, %{folio: "R2026W11298159"}} =
             RegistrarFolio.run(%{folio: "  r2026w11298159  "}, %{})
  end

  test "rechaza un folio vacío sin avanzar de paso" do
    assert {:ok, %{step: :para_presentar, error_folio: mensaje}} =
             RegistrarFolio.run(%{folio: "   "}, %{})

    assert mensaje =~ "Escribí el folio"
    assert Ash.read!(Reclamo) == []
  end

  test "rechaza un folio demasiado corto" do
    assert {:ok, %{step: :para_presentar, error_folio: mensaje}} =
             RegistrarFolio.run(%{folio: "R123"}, %{})

    assert mensaje =~ "corto"
  end

  test "avisa cuando el folio ya estaba registrado, sin romper" do
    {:ok, _} = RegistrarFolio.run(%{folio: "R2026W11298159"}, %{})

    assert {:ok, %{step: :para_presentar, error_folio: mensaje}} =
             RegistrarFolio.run(%{folio: "R2026W11298159"}, %{})

    assert mensaje =~ "ya estaba registrado"
    assert length(Ash.read!(Reclamo)) == 1
  end
end
