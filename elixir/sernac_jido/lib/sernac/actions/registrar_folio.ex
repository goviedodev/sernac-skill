defmodule Sernac.Actions.RegistrarFolio do
  @moduledoc """
  Guarda el número de folio que SERNAC entregó al presentar el reclamo.

  Es el único dato que se persiste (ver `Sernac.Reclamos.Reclamo`). El folio llega de
  quien haya presentado el reclamo: hoy la persona lo copia del portal y lo pega; si más
  adelante se completa la automatización local con Playwright, el folio entrará por acá
  igual, sin cambiar nada más.
  """
  use Jido.Action,
    name: "registrar_folio",
    description: "Persiste el folio entregado por SERNAC",
    schema: [
      folio: [type: :string, required: true]
    ]

  alias Sernac.Reclamos.Reclamo

  @impl true
  def run(%{folio: folio}, _context) do
    case normalizar(folio) do
      {:ok, folio} -> persistir(folio)
      {:error, motivo} -> {:ok, %{step: :para_presentar, error_folio: motivo}}
    end
  end

  defp persistir(folio) do
    Reclamo
    |> Ash.Changeset.for_create(:registrar, %{folio: folio})
    |> Ash.create()
    |> case do
      {:ok, reclamo} ->
        {:ok, %{step: :listo, folio: reclamo.folio, error_folio: nil}}

      # El folio es único: repetirlo casi siempre significa que la persona volvió a pegar
      # el mismo. Se trata como aviso, no como error del sistema.
      {:error, %Ash.Error.Invalid{}} ->
        {:ok, %{step: :para_presentar, error_folio: "Ese folio ya estaba registrado."}}

      {:error, otro} ->
        {:error, otro}
    end
  end

  # No se valida contra un formato fijo: los folios reales del portal lucen como
  # "R2026W11298159", pero el formato no está documentado y podría variar. Se rechaza
  # solo lo que claramente no es un folio.
  defp normalizar(folio) do
    limpio = folio |> String.trim() |> String.upcase()

    cond do
      limpio == "" -> {:error, "Escribí el folio que te entregó SERNAC."}
      String.length(limpio) < 6 -> {:error, "Ese folio parece muy corto. Revisalo."}
      String.length(limpio) > 40 -> {:error, "Ese folio parece muy largo. Revisalo."}
      true -> {:ok, limpio}
    end
  end
end
