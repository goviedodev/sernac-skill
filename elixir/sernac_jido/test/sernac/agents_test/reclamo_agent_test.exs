defmodule Sernac.Agents.ReclamoAgentTest do
  use Sernac.DataCase, async: false

  alias Sernac.Actions.{
    Aprobar,
    Rechazar,
    RecibirRelato,
    RegistrarFolio,
    Reiniciar,
    ResponderCampoPortal,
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

  # El tramo que nace del formulario del portal, no del relato. Se necesita un `mercado`
  # para que haya schema que consultar: el MockClient no lo infiere (deja todo en nil), así
  # que acá se siembra explícitamente — es lo que en producción devuelve el LLM real.
  describe "preguntas que salen del formulario del portal" do
    setup do
      on_exit(fn -> File.rm(Aprobar.ruta_pendiente()) end)
      :ok
    end

    defp hasta_aprobar do
      agent = ReclamoAgent.new(state: %{datos: %{mercado: "Mercado de prueba"}})

      {agent, _} =
        ReclamoAgent.cmd(agent, {RecibirRelato, %{relato: "Me cobraron de más"}})
        |> avanzar_hasta_aprobacion()

      elem(ReclamoAgent.cmd(agent, Aprobar), 0)
    end

    test "aprobar el texto no alcanza: primero pregunta lo que el relato no dio" do
      agent = hasta_aprobar()

      assert agent.state.step == :pidiendo_dato_portal
      assert agent.state.campo_portal_pendiente["name"] == "medioPago"
    end

    test "va preguntando de a uno hasta completar el formulario" do
      agent = hasta_aprobar()

      {agent, _} = ReclamoAgent.cmd(agent, {ResponderCampoPortal, %{respuesta: "efectivo"}})
      assert agent.state.campo_portal_pendiente["name"] == "numCliente"

      {agent, _} = ReclamoAgent.cmd(agent, {ResponderCampoPortal, %{respuesta: "9876"}})
      assert agent.state.campo_portal_pendiente["id"] == "campoSoloConId"

      {agent, _} = ReclamoAgent.cmd(agent, {ResponderCampoPortal, %{respuesta: "último"}})
      assert agent.state.step == :para_presentar

      # La respuesta libre quedó traducida al valor que acepta el portal.
      assert agent.state.datos_portal["medioPago"] == "1"
      assert agent.state.datos_portal["numCliente"] == "9876"
    end

    test "reiniciar limpia también lo respondido del portal" do
      agent = hasta_aprobar()
      {agent, _} = ReclamoAgent.cmd(agent, {ResponderCampoPortal, %{respuesta: "efectivo"}})

      {agent, _} = ReclamoAgent.cmd(agent, Reiniciar)

      assert agent.state.step == :esperando_relato
      assert agent.state.datos_portal in [nil, %{}]
      assert agent.state.campo_portal_pendiente in [nil, %{}]
    end
  end

  # Un mercado sin schema descubierto no puede bloquear el flujo: se salta el tramo del
  # portal y se presenta igual (el comportamiento que existía antes de Sernac.Formularios).
  test "un mercado sin schema pasa directo a presentar" do
    agent = ReclamoAgent.new(state: %{datos: %{mercado: "Mercado Que No Existe"}})

    {agent, _} =
      ReclamoAgent.cmd(agent, {RecibirRelato, %{relato: "x"}})
      |> avanzar_hasta_aprobacion()

    {agent, _} = ReclamoAgent.cmd(agent, Aprobar)

    assert agent.state.step == :para_presentar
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
