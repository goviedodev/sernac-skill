defmodule Sernac.Agents.ReclamoAgent do
  @moduledoc """
  Versión mínima del Agent de reclamos SERNAC: valida el patrón
  Agent + AgentServer + Signals de Jido end-to-end (sin LLM ni browser
  automation todavía, ver `Sernac.Actions.*`).

  Máquina de estados (`step`):

      :esperando_relato → recibe "enviar_relato" → extrae datos con LLM
        ├── falta un dato obligatorio → :pidiendo_dato (pregunta puntual)
        └── están todos los datos → redacta el texto → :esperando_aprobacion
      :pidiendo_dato → recibe "responder_dato" → vuelve a decidir (mismo que arriba)
      :esperando_aprobacion → recibe "aprobar" → :para_presentar
      :esperando_aprobacion → recibe "rechazar" → :esperando_relato
      :para_presentar → recibe "registrar_folio" → :listo (persiste el folio real)
      :listo → recibe "reiniciar" → :esperando_relato (limpia todo)

  El reclamo lo presenta la persona en su propio navegador y vuelve con el folio: en
  celular la automatización es imposible, y en un servidor exigiría recibir su
  ClaveÚnica. Ver `Sernac.Actions.Aprobar`.
  """
  use Jido.Agent,
    name: "reclamo_agent",
    description: "Conversación de recolección + aprobación de un reclamo SERNAC",
    schema: [
      step: [type: :atom, default: :esperando_relato],
      datos: [type: :map, default: %{}],
      campo_pendiente: [type: :string, default: ""],
      texto: [type: :string, default: ""],
      folio: [type: :string, default: ""],
      error_folio: [type: :string, default: ""]
    ],
    signal_routes: [
      {"enviar_relato", Sernac.Actions.RecibirRelato},
      {"responder_dato", Sernac.Actions.ResponderDato},
      {"aprobar", Sernac.Actions.Aprobar},
      {"rechazar", Sernac.Actions.Rechazar},
      {"registrar_folio", Sernac.Actions.RegistrarFolio},
      {"reiniciar", Sernac.Actions.Reiniciar}
    ]
end
