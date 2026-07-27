defmodule Sernac.Agents.ReclamoAgentTest do
  use Sernac.DataCase, async: true

  alias Sernac.Actions.{
    Aprobar,
    Rechazar,
    RecibirRelato,
    RegistrarFolio,
    Reiniciar,
    ResponderDato
  }

  alias Sernac.Agents.ReclamoAgent

  test "recorre el flujo completo: relato -> preguntas -> aprobación -> folio -> reinicio" do
    agent = ReclamoAgent.new()
    assert agent.state.step == :esperando_relato

    {agent, _} =
      ReclamoAgent.cmd(agent, {RecibirRelato, %{relato: "Una empresa me cobró de más"}})

    assert agent.state.step == :pidiendo_dato
    assert agent.state.campo_pendiente == "empresa"

    {agent, _} = ReclamoAgent.cmd(agent, {ResponderDato, %{respuesta: "Movistar"}})
    assert agent.state.campo_pendiente == "producto"

    {agent, _} = ReclamoAgent.cmd(agent, {ResponderDato, %{respuesta: "Plan celular"}})
    assert agent.state.campo_pendiente == "fecha"

    {agent, _} = ReclamoAgent.cmd(agent, {ResponderDato, %{respuesta: "2026-07-01"}})
    # descripcion ya vino llena desde el relato inicial (la usa la extracción)
    assert agent.state.campo_pendiente == "solicitud"

    {agent, _} = ReclamoAgent.cmd(agent, {ResponderDato, %{respuesta: "Devolución del cobro"}})
    assert agent.state.campo_pendiente == "monto"

    {agent, _} = ReclamoAgent.cmd(agent, {ResponderDato, %{respuesta: "15000"}})
    assert agent.state.step == :esperando_aprobacion
    assert agent.state.datos.monto == 15_000
    assert agent.state.texto != ""

    {agent, _} = ReclamoAgent.cmd(agent, Aprobar)
    assert agent.state.step == :para_presentar

    # El folio lo trae la persona desde el portal: la aplicación no presenta el reclamo.
    {agent, _} = ReclamoAgent.cmd(agent, {RegistrarFolio, %{folio: "R2026W11298159"}})
    assert agent.state.step == :listo
    assert agent.state.folio == "R2026W11298159"

    {agent, _} = ReclamoAgent.cmd(agent, Reiniciar)
    assert agent.state.step == :esperando_relato
    assert agent.state.datos in [nil, %{}]
  end

  test "rechazar vuelve a pedir el relato sin persistir nada" do
    agent = ReclamoAgent.new()

    {agent, _} =
      ReclamoAgent.cmd(agent, {RecibirRelato, %{relato: "x"}})
      |> avanzar_hasta_aprobacion()

    {agent, _} = ReclamoAgent.cmd(agent, Rechazar)

    assert agent.state.step == :esperando_relato
    assert Sernac.Reclamos.Reclamo |> Ash.read!() == []
  end

  defp avanzar_hasta_aprobacion({agent, directives}) do
    if agent.state.step == :pidiendo_dato do
      ReclamoAgent.cmd(agent, {ResponderDato, %{respuesta: "dato de prueba"}})
      |> avanzar_hasta_aprobacion()
    else
      {agent, directives}
    end
  end
end
