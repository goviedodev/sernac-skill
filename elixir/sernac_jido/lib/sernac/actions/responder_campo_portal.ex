defmodule Sernac.Actions.ResponderCampoPortal do
  @moduledoc """
  Guarda la respuesta a un campo del formulario del portal y vuelve a decidir si falta
  alguno más (`Sernac.Actions.Aprobar.avanzar/3`).

  ## Por qué no reusa `ResponderDato`

  `ResponderDato` hace `String.to_existing_atom/1` sobre el nombre del campo, porque los
  seis campos del relato son una lista fija de átomos conocidos en compilación. Los campos
  del portal salen del schema en runtime (`Sernac.Formularios`), así que sus nombres son
  strings arbitrarios: pasarlos por `to_existing_atom/1` reventaría, y crearlos como átomos
  sería una fuga de memoria a merced de lo que devuelva un sitio externo.

  ## Traducir la respuesta a lo que el portal acepta

  Muchos campos del portal son listas cerradas: `medioPago` tiene 12 opciones exactas. La
  persona no responde con esas etiquetas — dice "con la tarjeta del banco", y el valor que
  hay que mandar es `"3"` (*Tarjeta de crédito bancaria*). Esa traducción la hace el LLM
  (`Sernac.LLM.mapear_opcion/2`), que es lo que separa a un agente de un formulario web.

  Si el LLM no logra mapearla a ninguna opción, se vuelve a preguntar el mismo campo en vez
  de elegir cualquiera: un reclamo es una gestión legal, y un dato inventado queda
  registrado a nombre de la persona.
  """
  use Jido.Action,
    name: "responder_campo_portal",
    description: "Guarda la respuesta a un campo del formulario del portal",
    schema: [
      respuesta: [type: :string, required: true]
    ]

  alias Sernac.Actions.Aprobar
  alias Sernac.Formularios
  alias Sernac.LLM

  @impl true
  def run(%{respuesta: respuesta}, context) do
    state = context.state
    campo = state[:campo_portal_pendiente] || %{}
    datos_portal = state[:datos_portal] || %{}

    case interpretar(campo, respuesta) do
      {:ok, valor} ->
        clave = Formularios.clave(campo)

        Aprobar.avanzar(
          state[:datos] || %{},
          state[:texto] || "",
          Map.put(datos_portal, clave, valor)
        )

      # Sin valor utilizable no se avanza: se deja el mismo campo pendiente para volver a
      # preguntarlo, con una nota de por qué.
      {:error, motivo} ->
        {:ok,
         %{
           step: :pidiendo_dato_portal,
           datos_portal: datos_portal,
           campo_portal_pendiente: Map.put(campo, "aviso", motivo)
         }}
    end
  end

  # Campo de texto libre: se toma tal cual, solo se rechaza el vacío.
  defp interpretar(%{"opciones" => opciones} = _campo, respuesta) when opciones in [nil, []] do
    case String.trim(respuesta) do
      "" -> {:error, "Necesito una respuesta para poder seguir."}
      valor -> {:ok, valor}
    end
  end

  # Lista cerrada: la respuesta libre tiene que terminar en uno de los valores del portal.
  defp interpretar(campo, respuesta) do
    opciones = campo["opciones"]

    case Enum.find(opciones, &(&1["valor"] == String.trim(respuesta))) do
      # La UI manda el valor exacto cuando la persona elige del desplegable; ahí no hace
      # falta gastar una llamada al LLM.
      %{"valor" => valor} ->
        {:ok, valor}

      nil ->
        mapear_con_llm(campo, respuesta)
    end
  end

  defp mapear_con_llm(campo, respuesta) do
    case LLM.client().mapear_opcion(respuesta, campo) do
      {:ok, valor} ->
        if Enum.any?(campo["opciones"], &(&1["valor"] == valor)) do
          {:ok, valor}
        else
          # El modelo devolvió algo que no está en la lista del portal: se descarta.
          {:error, aviso(campo)}
        end

      {:error, _motivo} ->
        {:error, aviso(campo)}
    end
  end

  defp aviso(campo) do
    opciones = Enum.map_join(campo["opciones"] || [], ", ", & &1["texto"])

    "No pude relacionar tu respuesta con ninguna de las opciones del portal (#{opciones}). ¿Cuál de esas se acerca más?"
  end
end
