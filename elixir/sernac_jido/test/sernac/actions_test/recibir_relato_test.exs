defmodule Sernac.Actions.RecibirRelatoTest do
  use ExUnit.Case, async: true

  alias Sernac.Actions.RecibirRelato

  defp context(datos \\ %{}), do: %{state: %{datos: datos}}

  test "si falta un dato obligatorio, pide ese campo puntual" do
    assert {:ok, %{step: :pidiendo_dato, campo_pendiente: "empresa"}} =
             RecibirRelato.run(%{relato: "me cobraron de más"}, context())
  end

  test "conserva los datos ya conocidos y no vuelve a preguntarlos" do
    datos_previos = %{empresa: "Movistar", producto: "Plan celular"}

    assert {:ok, %{campo_pendiente: "fecha", datos: datos}} =
             RecibirRelato.run(%{relato: "me cobraron de más"}, context(datos_previos))

    assert datos.empresa == "Movistar"
    assert datos.producto == "Plan celular"
  end

  test "cuando ya están todos los datos, redacta el texto y pasa a esperando_aprobacion" do
    datos_completos = %{
      empresa: "Movistar",
      producto: "Plan celular",
      fecha: "2026-07-01",
      solicitud: "Devolución",
      monto: 15_000
    }

    assert {:ok, %{step: :esperando_aprobacion, texto: texto}} =
             RecibirRelato.run(%{relato: "me cobraron de más"}, context(datos_completos))

    assert texto != ""
  end
end
