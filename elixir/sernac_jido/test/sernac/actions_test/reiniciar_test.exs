defmodule Sernac.Actions.ReiniciarTest do
  use ExUnit.Case, async: true

  alias Sernac.Actions.Reiniciar

  test "vuelve al estado inicial" do
    assert {:ok, %{step: :esperando_relato, texto: nil, folio: nil}} = Reiniciar.run(%{}, %{})
  end
end
