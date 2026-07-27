defmodule Sernac.Actions.RechazarTest do
  use ExUnit.Case, async: true

  alias Sernac.Actions.Rechazar

  test "vuelve a pedir el relato" do
    assert {:ok, %{step: :esperando_relato, texto: nil}} = Rechazar.run(%{}, %{})
  end
end
