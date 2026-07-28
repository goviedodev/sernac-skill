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
      :esperando_aprobacion → recibe "rechazar" → :esperando_relato
      :esperando_aprobacion → recibe "aprobar" → decide con Sernac.Formularios
        ├── el formulario pide algo que el relato no dio → :pidiendo_dato_portal
        └── no falta nada → :para_presentar
      :pidiendo_dato_portal → recibe "responder_campo_portal" → vuelve a decidir
      :para_presentar → recibe "presentar" → :presentando (abre el navegador)
      :para_presentar → recibe "registrar_folio" → :listo (folio pegado a mano)
      :presentando → recibe "portal.progreso" → :presentando (va contando qué hace)
      :presentando → recibe "portal.pregunta" → :pregunta_en_vivo
      :pregunta_en_vivo → recibe "responder_en_vivo" → :presentando (sigue el navegador)
      :presentando → recibe "portal.resultado" → :listo (con folio) | :para_presentar
      :listo → recibe "reiniciar" → :esperando_relato (limpia todo)

  ## Los dos tramos de preguntas, y por qué son distintos

  `datos` son los seis campos que se extraen del relato (ver `Sernac.LLM.campos/0`): claves
  **átomo**, lista fija, preguntas escritas a mano.

  `datos_portal` son los campos que exige el formulario real de SERNAC y que nadie menciona
  al contar su problema (medio de pago, N° de cliente, cómo contactó a la empresa…). Sus
  claves son **strings** porque salen del schema del portal en runtime, no de una lista fija
  en el código: por eso tienen su propia Action (`Sernac.Actions.ResponderCampoPortal`) en
  vez de reusar `ResponderDato`, que convierte a átomo con `String.to_existing_atom/1`.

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
      datos_portal: [type: :map, default: %{}],
      campo_portal_pendiente: [type: :map, default: %{}],
      texto: [type: :string, default: ""],
      folio: [type: :string, default: ""],
      error_folio: [type: :string, default: ""],
      # Lo que va reportando el navegador mientras presenta (ver Sernac.Browser.Sesion).
      progreso: [type: {:list, :map}, default: []],
      pregunta_en_vivo: [type: :map, default: %{}],
      error_presentacion: [type: :string, default: ""]
    ],
    signal_routes: [
      {"enviar_relato", Sernac.Actions.RecibirRelato},
      {"responder_dato", Sernac.Actions.ResponderDato},
      {"aprobar", Sernac.Actions.Aprobar},
      {"responder_campo_portal", Sernac.Actions.ResponderCampoPortal},
      {"rechazar", Sernac.Actions.Rechazar},
      {"registrar_folio", Sernac.Actions.RegistrarFolio},
      {"reiniciar", Sernac.Actions.Reiniciar},
      # Presentación con el navegador. Los "portal.*" no nacen en la pantalla sino en
      # Sernac.Browser.Sesion, que los manda con AgentServer.cast/2 a medida que el
      # navegador avanza.
      {"presentar", Sernac.Actions.Presentar},
      {"responder_en_vivo", Sernac.Actions.ResponderEnVivo},
      {"portal.progreso", Sernac.Actions.RecibirEventoPortal},
      {"portal.pregunta", Sernac.Actions.RecibirEventoPortal},
      {"portal.resultado", Sernac.Actions.RecibirEventoPortal},
      {"portal.terminado", Sernac.Actions.RecibirEventoPortal}
    ]
end
