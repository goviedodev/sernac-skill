defmodule Sernac.Actions.RecibirRelato do
  @moduledoc """
  Recibe el relato inicial del usuario, extrae datos estructurados con `Sernac.LLM`
  (empresa, producto, fecha, descripción, solicitud, monto) y decide: si falta algún
  campo obligatorio, pide ese campo puntual (`Sernac.Actions.ResponderDato` sigue desde
  ahí); si no falta nada, redacta el texto formal y lo deja pendiente de aprobación.
  """
  use Jido.Action,
    name: "recibir_relato",
    description: "Extrae datos del relato y redacta el texto, o pide el próximo dato que falte",
    schema: [
      relato: [type: :string, required: true]
    ]

  alias Sernac.LLM

  @impl true
  def run(%{relato: relato}, context) do
    datos_previos = context.state[:datos] || %{}

    with {:ok, datos} <- LLM.client().extract_reclamo_data(relato, datos_previos) do
      avanzar(datos)
    end
  end

  @doc "Decide el próximo paso una vez que `datos` está actualizado (usado también por ResponderDato)."
  def avanzar(datos) do
    case LLM.campo_faltante(datos) do
      nil ->
        with {:ok, texto} <- LLM.client().draft_text(datos) do
          {:ok, %{step: :esperando_aprobacion, datos: datos, texto: texto, campo_pendiente: nil}}
        end

      campo ->
        {:ok,
         %{
           step: :pidiendo_dato,
           datos: datos,
           campo_pendiente: to_string(campo),
           texto: LLM.pregunta_para(campo)
         }}
    end
  end
end
