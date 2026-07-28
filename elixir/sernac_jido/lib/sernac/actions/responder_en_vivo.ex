defmodule Sernac.Actions.ResponderEnVivo do
  @moduledoc """
  Le pasa al navegador —que sigue abierto, esperando— la respuesta que la persona escribió
  en la pantalla.

  Es el tramo de vuelta del ciclo que abre `"portal.pregunta"`: el formulario pidió algo
  que la conversación no había previsto, el recorrido se detuvo sin cerrar la sesión del
  portal, y acá esa respuesta vuelve al script para que siga desde donde estaba.

  La respuesta viaja con el `id` de la pregunta. `priv/scripts/canal.js` descarta cualquier
  respuesta con otro id: si una llegara tarde, escribirla en el campo que esté abierto en
  ese momento significaría poner un dato equivocado en un trámite legal.
  """
  use Jido.Action,
    name: "responder_en_vivo",
    description: "Manda al navegador la respuesta a una pregunta que hizo en vivo",
    schema: [
      respuesta: [type: :string, required: true]
    ]

  alias Sernac.Browser.Sesion
  alias Sernac.Notificaciones

  @impl true
  def run(%{respuesta: respuesta}, context) do
    estado = context.state
    agente_id = context.agent.id
    pregunta = estado[:pregunta_en_vivo] || %{}

    case Sesion.responder(agente_id, pregunta["id"], respuesta) do
      :ok ->
        cambios = %{step: :presentando, pregunta_en_vivo: nil}
        {:ok, cambios, [Notificaciones.a_la_pantalla(agente_id, cambios)]}

      # El navegador se cerró mientras la persona escribía: no hay a quién mandarle la
      # respuesta, y quedarse en `:pregunta_en_vivo` dejaría la pantalla trabada.
      {:error, :sin_sesion} ->
        cambios = %{
          step: :para_presentar,
          pregunta_en_vivo: nil,
          error_presentacion:
            "El navegador se cerró antes de recibir tu respuesta. Podés volver a presentarlo."
        }

        {:ok, cambios, [Notificaciones.a_la_pantalla(agente_id, cambios)]}
    end
  end
end
