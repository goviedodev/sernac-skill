defmodule Sernac.Notificaciones do
  @moduledoc """
  Canal por el que el Agent le avisa a la pantalla cosas que ella no pidió.

  Durante la conversación no hace falta: cada clic es un `Jido.AgentServer.call/3`
  síncrono, y el LiveView recibe el estado actualizado en la misma respuesta. Pero cuando
  el navegador está trabajando, los cambios nacen del otro lado — un paso que se completó,
  una pregunta que apareció, el folio que devolvió el portal — y no hay ningún `call` en
  vuelo esperándolos.

  Ahí entra el mecanismo asíncrono de Jido: la Action devuelve un `%Directive.Emit{}` con
  dispatch a PubSub, el runtime lo despacha fuera del ciclo de la Action, y el LiveView
  —suscrito al tópico de su reclamo— lo recibe en `handle_info/2`. Ningún proceso queda
  bloqueado esperando.
  """

  alias Jido.Agent.Directive
  alias Jido.Signal

  @tipo "reclamo.actualizado"

  @doc "Tópico de PubSub de un reclamo. Cada conversación tiene el suyo."
  @spec topic(String.t()) :: String.t()
  def topic(agente_id), do: "reclamo:#{agente_id}"

  @doc "Tipo del Signal que viaja a la pantalla; el LiveView machea contra esto."
  @spec tipo() :: String.t()
  def tipo, do: @tipo

  @doc """
  Directive que le manda a la pantalla el estado que tiene que reflejar.

  Se manda el estado ya resuelto en vez de un "algo cambió, andá a buscarlo": ahorra que el
  LiveView tenga que hacer un `call` de vuelta al Agent por cada evento del navegador, que
  son varios por segundo mientras llena el formulario.
  """
  @spec a_la_pantalla(String.t(), map()) :: Directive.Emit.t()
  def a_la_pantalla(agente_id, estado) do
    %Directive.Emit{
      signal: Signal.new!(@tipo, estado, source: "/agente/#{agente_id}"),
      dispatch: {:pubsub, target: Sernac.PubSub, topic: topic(agente_id)}
    }
  end
end
