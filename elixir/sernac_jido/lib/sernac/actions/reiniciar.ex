defmodule Sernac.Actions.Reiniciar do
  @moduledoc "Vuelve el Agent a su estado inicial para iniciar un nuevo reclamo."
  use Jido.Action,
    name: "reiniciar",
    description: "Reinicia la conversación para un nuevo reclamo"

  @impl true
  def run(_params, _context) do
    # El estado se fusiona con deep merge (ver Jido.Agent.State.merge/2): devolver
    # `datos: %{}` no limpiaría un mapa ya lleno (mezclar con vacío es un no-op).
    # `nil` sí reemplaza, porque solo se recursa cuando ambos lados son mapas.
    {:ok,
     %{
       step: :esperando_relato,
       texto: nil,
       folio: nil,
       datos: nil,
       campo_pendiente: nil,
       datos_portal: nil,
       campo_portal_pendiente: nil,
       error_folio: nil,
       progreso: nil,
       pregunta_en_vivo: nil,
       error_presentacion: nil
     }}
  end
end
