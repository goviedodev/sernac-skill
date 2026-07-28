defmodule Sernac.Actions.Aprobar do
  @moduledoc """
  La persona aprobó el texto del reclamo. Acá se decide si ya se puede presentar o si el
  formulario del portal todavía pide datos que la conversación nunca recolectó.

  Aprobar el texto **no** alcanza para presentar: el relato da seis campos, y el formulario
  real de SERNAC pide bastante más (ver `Sernac.Formularios`). Los que faltan no son
  omisiones de la persona — son cosas que nadie menciona al contar que le cobraron de más:
  el medio de pago, el N° de cliente, cómo se contactó con la empresa. Preguntarlos acá,
  antes de abrir el navegador, es la diferencia entre un trámite que se completa y uno que
  se frena a mitad de camino con la sesión del portal ya abierta.

  Cuando no falta nada, deja el reclamo listo en `priv/scripts/reclamo_pendiente.json` — de
  ahí lo toma `mix sernac.presentar`, que abre el navegador y donde la persona escribe su
  propia ClaveÚnica (esta Action nunca la ve). No automatiza el navegador por su cuenta:
  esta Action corre en el proceso web y bloquearlo los minutos que tarda un login humano
  dejaría la conversación colgada (ver `Sernac.Browser.Bridge`).
  """
  use Jido.Action,
    name: "aprobar",
    description: "Marca el texto como aprobado y decide si falta preguntar datos del portal"

  alias Sernac.Browser.Bridge
  alias Sernac.Formularios

  @impl true
  def run(_params, context) do
    state = context.state

    avanzar(
      state[:datos] || %{},
      state[:texto] || "",
      state[:datos_portal] || %{}
    )
  end

  @doc """
  Decide el próximo paso según lo que el formulario del portal todavía necesite.

  Pública porque `Sernac.Actions.ResponderCampoPortal` vuelve acá después de cada
  respuesta, igual que `ResponderDato` vuelve a `RecibirRelato.avanzar/1`.
  """
  @spec avanzar(map(), String.t(), map()) :: {:ok, map()}
  def avanzar(datos, texto, datos_portal) do
    case Formularios.siguiente_faltante(datos[:mercado], datos_portal) do
      nil ->
        guardar_pendiente(datos, texto, datos_portal)
        {:ok, %{step: :para_presentar, datos_portal: datos_portal, campo_portal_pendiente: nil}}

      campo ->
        {:ok,
         %{step: :pidiendo_dato_portal, datos_portal: datos_portal, campo_portal_pendiente: campo}}
    end
  end

  defp guardar_pendiente(datos, texto, datos_portal) do
    contenido =
      Jason.encode!(
        %{
          mercado: datos[:mercado],
          datos: datos,
          texto: texto,
          campos_portal: datos_portal
        },
        pretty: true
      )

    File.write!(ruta_pendiente(), contenido)
  end

  # Configurable para que `mix test` nunca escriba en priv/scripts/ de verdad (ver
  # config/test.exs) — el valor real que usa `mix sernac.presentar` es el default.
  @doc false
  def ruta_pendiente do
    Application.get_env(
      :sernac_jido,
      :reclamo_pendiente_path,
      Path.join(Bridge.directorio_scripts(), "reclamo_pendiente.json")
    )
  end
end
