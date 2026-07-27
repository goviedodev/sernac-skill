defmodule Sernac.Actions.ResponderDatoTest do
  use ExUnit.Case, async: true

  alias Sernac.Actions.ResponderDato

  defp context(campo_pendiente, datos \\ %{}) do
    %{state: %{campo_pendiente: campo_pendiente, datos: datos}}
  end

  test "guarda la respuesta y pide el siguiente dato que falte" do
    assert {:ok, %{campo_pendiente: "producto", datos: %{empresa: "Movistar"}}} =
             ResponderDato.run(%{respuesta: "Movistar"}, context("empresa"))
  end

  test "convierte el monto a entero" do
    datos_previos = %{
      empresa: "Movistar",
      producto: "Plan",
      fecha: "hoy",
      descripcion: "me cobraron de más",
      solicitud: "reembolso"
    }

    assert {:ok, %{step: :esperando_aprobacion, datos: datos}} =
             ResponderDato.run(%{respuesta: "15000"}, context("monto", datos_previos))

    assert datos.monto == 15_000
  end

  test "un monto no numérico se guarda como 0" do
    assert {:ok, %{datos: %{monto: 0}}} =
             ResponderDato.run(%{respuesta: "no aplica"}, context("monto"))
  end
end
