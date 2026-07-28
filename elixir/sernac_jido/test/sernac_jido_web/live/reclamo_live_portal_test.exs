defmodule SernacWeb.ReclamoLivePortalTest do
  @moduledoc """
  El tramo de preguntas que nace del formulario del portal, visto desde la pantalla.

  `async: false` porque se configura el mercado que devuelve el `MockClient` con
  `Application.put_env/3`, que es global al nodo. Los demás tests del LiveView corren sin
  esa config y por eso no entran a este tramo.
  """
  use SernacWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ecto.Adapters.SQL.Sandbox
  alias Sernac.Actions.Aprobar

  setup do
    pid = Sandbox.start_owner!(Sernac.Repo, shared: false)
    Application.put_env(:sernac_jido, :mock_mercado, "Mercado de prueba")

    on_exit(fn ->
      Application.delete_env(:sernac_jido, :mock_mercado)
      File.rm(Aprobar.ruta_pendiente())
      Sandbox.stop_owner(pid)
    end)

    :ok
  end

  # El MockClient resuelve "descripcion" del relato inicial; faltan los otros 5 campos.
  defp hasta_aprobar(view) do
    view |> form("form", %{"relato" => "Me cobraron de más"}) |> render_submit()
    for _ <- 1..5, do: view |> form("form", %{"respuesta" => "dato de prueba"}) |> render_submit()
    view |> element("button", "Aprobar texto") |> render_click()
  end

  test "después de aprobar, pregunta lo que el formulario pide y el relato no dio", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html = hasta_aprobar(view)

    assert html =~ "pide algunos datos más que no mencionaste"
    assert html =~ "¿Qué medio de pago utilizó?"
    refute html =~ "Copiar reclamo", "todavía no debería estar en el paso de presentar"
  end

  # Las opciones son las reales del portal: si la persona elige del desplegable, no hace
  # falta que el LLM adivine a qué se refería.
  test "un campo de lista cerrada se muestra como desplegable con las opciones del portal",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html = hasta_aprobar(view)

    assert html =~ "<select"
    assert html =~ "Tarjeta de crédito bancaria"
    assert html =~ "No pagué nada"
  end

  test "responder cada campo lleva al siguiente y termina en presentar", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    hasta_aprobar(view)

    # medioPago: se elige del desplegable, llega el valor del portal.
    html = view |> form("form", %{"respuesta" => "3"}) |> render_submit()
    assert html =~ "N° de cliente"
    assert html =~ "Tarjeta de crédito bancaria", "el historial muestra la etiqueta, no el código"

    html = view |> form("form", %{"respuesta" => "98765"}) |> render_submit()
    assert html =~ "Campo que solo trae id"

    html = view |> form("form", %{"respuesta" => "lo que sea"}) |> render_submit()
    assert html =~ "Copiar reclamo", "con todo respondido, ya se puede presentar"
  end

  # Lo que hace que esto sea un agente: la persona contesta como hablaría, no eligiendo
  # de una lista, y el agente lo traduce al código que el portal acepta.
  test "una respuesta escrita con las propias palabras se traduce a la opción del portal",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    hasta_aprobar(view)

    html =
      view
      |> form("form", %{"respuesta" => "", "respuesta_libre" => "pagué en efectivo"})
      |> render_submit()

    assert html =~ "N° de cliente", "mapeó la respuesta y avanzó al próximo campo"
  end

  # Es la garantía de que no se inventa un dato en un trámite legal.
  test "una respuesta que no calza con ninguna opción se vuelve a preguntar", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    hasta_aprobar(view)

    html =
      view
      |> form("form", %{"respuesta" => "", "respuesta_libre" => "no tengo idea"})
      |> render_submit()

    assert html =~ "No pude relacionar tu respuesta"
    assert html =~ "¿Qué medio de pago utilizó?", "sigue pidiendo el mismo campo"
  end
end
