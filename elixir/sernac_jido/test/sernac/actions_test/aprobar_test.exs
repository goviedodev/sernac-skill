defmodule Sernac.Actions.AprobarTest do
  use Sernac.DataCase, async: false

  alias Sernac.Actions.Aprobar
  alias Sernac.Reclamos.Reclamo

  defp context(datos \\ %{}, texto \\ "texto de prueba"),
    do: %{state: %{datos: datos, texto: texto}}

  # config/test.exs apunta reclamo_pendiente_path a un archivo temporal, así que esto
  # nunca toca priv/scripts/reclamo_pendiente.json de verdad.
  setup do
    on_exit(fn -> File.rm(Aprobar.ruta_pendiente()) end)
    :ok
  end

  test "deja el reclamo listo para que la persona lo presente" do
    assert {:ok, %{step: :para_presentar}} = Aprobar.run(%{}, context())
  end

  # Presentar el reclamo requiere la ClaveÚnica de la persona, que la aplicación nunca
  # recibe. Aprobar el texto no puede, por lo tanto, dar nada por presentado ni inventar
  # un folio: el folio real llega después, de `mix sernac.presentar` o a mano, vía
  # Sernac.Actions.RegistrarFolio.
  test "no persiste nada en la base al aprobar" do
    {:ok, _} = Aprobar.run(%{}, context())

    assert Ash.read!(Reclamo) == []
  end

  test "deja el reclamo aprobado en disco para que mix sernac.presentar lo tome" do
    datos = %{empresa: "Movistar", mercado: "Telecomunicaciones"}
    texto = "Reclamo formal ya redactado y aprobado."

    {:ok, _} = Aprobar.run(%{}, context(datos, texto))

    contenido = Aprobar.ruta_pendiente() |> File.read!() |> Jason.decode!()

    assert contenido["mercado"] == "Telecomunicaciones"
    assert contenido["texto"] == texto
    assert contenido["datos"]["empresa"] == "Movistar"
  end
end
