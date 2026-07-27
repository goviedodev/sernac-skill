defmodule Sernac.Actions.Aprobar do
  @moduledoc """
  La persona aprobó el texto: queda listo para presentarlo en el portal del SERNAC.

  No presenta nada por sí sola ni inventa un folio. En celular —el caso más común— la
  automatización del portal es imposible, y en un servidor requeriría recibir la
  ClaveÚnica del usuario, que es identidad digital nacional. Así que la presentación la
  hace la persona en su propio navegador, con sus propias credenciales, y después vuelve
  con el folio (ver `Sernac.Actions.RegistrarFolio`).
  """
  use Jido.Action,
    name: "aprobar",
    description: "Marca el texto como aprobado y listo para presentar en el portal"

  @impl true
  def run(_params, _context) do
    {:ok, %{step: :para_presentar}}
  end
end
