defmodule Sernac.Actions.RecibirEventoPortal do
  @moduledoc """
  Traduce lo que va reportando el navegador al estado que ve la persona en la pantalla.

  Son cuatro Signals, todos originados en `Sernac.Browser.Sesion` (nunca en la pantalla):

    * `"portal.progreso"` — un paso del recorrido, o un aviso de que el navegador quedó
      esperando a la persona (el login, que puede tardar minutos).
    * `"portal.pregunta"` — el formulario pide algo que no estaba previsto. Es el caso que
      la Fase A no puede anticipar: un campo condicional que recién aparece, o un cambio
      del portal. Acá el recorrido se detiene con el navegador abierto y se le pregunta a
      la persona.
    * `"portal.resultado"` — terminó el intento. Si trae folio, se persiste reusando
      `Sernac.Actions.RegistrarFolio`.
    * `"portal.terminado"` — el proceso del navegador se cerró.

  Cada uno devuelve además un `%Directive.Emit{}` a la pantalla: son cambios que el
  LiveView no pidió y de los que no se enteraría de otra forma (ver `Sernac.Notificaciones`).
  """
  use Jido.Action,
    name: "recibir_evento_portal",
    description: "Refleja en la conversación lo que reporta el navegador"

  alias Sernac.Actions.RegistrarFolio
  alias Sernac.Notificaciones

  # Se guardan los últimos pasos, no todos: el recorrido completo ya queda en el archivo de
  # resultado, y acá solo alimenta una lista en pantalla.
  @maximo_progreso 40

  @impl true
  def run(params, context) do
    estado = context.state
    agente_id = context.agent.id

    cambios = interpretar(params, estado, context)

    {:ok, cambios, [Notificaciones.a_la_pantalla(agente_id, cambios)]}
  end

  # El evento trae su propio tipo porque las cuatro rutas apuntan a esta misma Action: el
  # `signal_routes` del Agent no distingue por payload, así que se distingue acá.
  defp interpretar(%{tipo: "pregunta"} = params, _estado, _context) do
    %{
      step: :pregunta_en_vivo,
      pregunta_en_vivo: %{"id" => params[:id], "campo" => params[:campo]}
    }
  end

  defp interpretar(%{tipo: "resultado"} = params, estado, context) do
    case params[:folio] do
      folio when is_binary(folio) and folio != "" ->
        guardar_folio(folio, context)

      _sin_folio ->
        %{
          step: :para_presentar,
          pregunta_en_vivo: nil,
          progreso: agregar(estado, %{"paso" => motivo_de(params), "estado" => "falla"})
        }
    end
  end

  defp interpretar(%{tipo: "terminado"} = params, estado, _context) do
    # Si el navegador se cerró y el reclamo ya quedó registrado, no hay nada que cambiar:
    # pisar el step acá borraría el folio recién guardado de la pantalla.
    if estado[:step] == :listo do
      %{}
    else
      %{
        step: :para_presentar,
        pregunta_en_vivo: nil,
        progreso: agregar(estado, %{"paso" => fin_de(params), "estado" => "falla"})
      }
    end
  end

  defp interpretar(params, estado, _context) do
    %{progreso: agregar(estado, paso_de(params))}
  end

  defp guardar_folio(folio, context) do
    case RegistrarFolio.run(%{folio: folio}, context) do
      {:ok, cambios} -> Map.put(cambios, :pregunta_en_vivo, nil)
      {:error, _motivo} -> %{step: :para_presentar, error_folio: "No se pudo guardar el folio."}
    end
  end

  defp paso_de(params) do
    %{
      "paso" => params[:paso] || params[:detalle] || "…",
      "estado" => params[:estado] || "ok",
      "detalle" => params[:detalle]
    }
  end

  defp motivo_de(params) do
    cond do
      is_list(params[:pendientes]) and params[:pendientes] != [] ->
        "Quedaron campos sin completar: #{Enum.join(params[:pendientes], ", ")}"

      params[:motivo] ->
        "No se pudo presentar: #{params[:motivo]}"

      true ->
        "Se envió, pero no se pudo leer el folio. Revisá el portal y pegalo acá."
    end
  end

  defp fin_de(%{status: "timeout"}), do: "El navegador dejó de responder."
  defp fin_de(%{status: 0}), do: "El navegador se cerró."
  defp fin_de(_params), do: "El navegador se cerró antes de terminar."

  defp agregar(estado, paso) do
    (estado[:progreso] || []) |> Kernel.++([paso]) |> Enum.take(-@maximo_progreso)
  end
end
