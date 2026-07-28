defmodule Sernac.Actions.Presentar do
  @moduledoc """
  Arranca el navegador que va a presentar el reclamo, y devuelve de inmediato.

  ## Por qué esto no bloquea la conversación

  Presentar un reclamo tarda minutos: el login con ClaveÚnica lo hace una persona, a mano,
  y puede haber captcha o 2FA en el medio. Correr eso dentro de la Action dejaría el
  LiveView colgado todo ese tiempo — es la razón por la que hasta ahora la automatización
  vivía en una tarea Mix aparte.

  La Action no espera: devuelve un `%Directive.Spawn{}` y termina. El runtime de Jido
  arranca `Sernac.Browser.Sesion` bajo su supervisor, esa sesión se queda con el navegador,
  y desde ahí en adelante todo llega como Signals (`"portal.progreso"`,
  `"portal.pregunta"`, `"portal.resultado"`) que el Agent rutea como cualquier otro.

  La ClaveÚnica sigue sin pasar por acá: la persona la escribe en el navegador que se abre,
  igual que antes. Lo único que cambió es quién lo abre.
  """
  use Jido.Action,
    name: "presentar",
    description: "Lanza el navegador para presentar el reclamo, sin bloquear la conversación"

  alias Jido.Agent.Directive
  alias Sernac.Actions.Aprobar
  alias Sernac.Browser.Sesion
  alias Sernac.Notificaciones

  @impl true
  def run(_params, context) do
    agente_id = context.agent.id
    ruta = Aprobar.ruta_pendiente()

    cond do
      not File.exists?(ruta) ->
        {:ok, %{error_presentacion: "No encontré el reclamo aprobado. Volvé a aprobarlo."}}

      # Con una sesión viva ya hay un navegador abierto: abrir otro dejaría dos reclamos en
      # curso peleando por la misma sesión del portal.
      Sesion.whereis(agente_id) != nil ->
        {:ok, %{error_presentacion: "Ya hay una presentación en curso."}}

      true ->
        {:ok, estado(),
         [
           %Directive.Spawn{child_spec: sesion(agente_id, ruta), tag: :browser},
           Notificaciones.a_la_pantalla(agente_id, estado())
         ]}
    end
  end

  defp estado do
    %{
      step: :presentando,
      progreso: [],
      pregunta_en_vivo: nil,
      error_presentacion: nil
    }
  end

  # Solo se le pasa el id del agente: la sesión resuelve el pid por el Registry cada vez
  # que avisa algo. Pasarle `context.agent_server_pid` sería lo intuitivo y está mal — ver
  # la nota en `Sernac.Browser.Sesion.avisar/3`.
  defp sesion(agente_id, ruta) do
    {script, extra} = script()

    {Sesion, [agente_id: agente_id, script: script, args: extra ++ [ruta]]}
  end

  # Configurable para que los tests puedan ejercitar el ciclo completo contra el emulador
  # del canal (`priv/scripts/eco_canal.js`) en vez de abrir Chromium de verdad.
  defp script do
    Application.get_env(:sernac_jido, :presentacion_script, {"submit_reclamo.js", []})
  end
end
