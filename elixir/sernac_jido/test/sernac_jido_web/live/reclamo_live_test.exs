defmodule SernacWeb.ReclamoLiveTest do
  use SernacWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Ecto.Adapters.SQL.Sandbox

  setup do
    pid = Sandbox.start_owner!(Sernac.Repo, shared: false)
    on_exit(fn -> Sandbox.stop_owner(pid) end)
    :ok
  end

  defp allow_agents_db_access do
    for {_id, pid} <- Sernac.Jido.list_agents() do
      Sandbox.allow(Sernac.Repo, self(), pid)
    end
  end

  # El MockClient (config/test.exs) deja "descripcion" resuelta desde el relato inicial,
  # así que faltan otros 5 campos (empresa, producto, fecha, solicitud, monto) antes de
  # llegar a :esperando_aprobacion.
  defp completar_datos_faltantes(view) do
    for _ <- 1..5 do
      view |> form("form", %{"respuesta" => "dato de prueba"}) |> render_submit()
    end
  end

  test "un usuario completa el flujo de reclamo de punta a punta", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")
    assert html =~ "Contanos qué pasó"

    html =
      view
      |> form("form", %{"relato" => "Una empresa de cobranza me llama de forma insistente"})
      |> render_submit()

    assert html =~ "¿Cuál es el nombre de la empresa?"

    html = completar_datos_faltantes(view) |> List.last()

    assert html =~ "Borrador del reclamo"

    html = view |> element("button", "Aprobar texto") |> render_click()

    # La aplicación no presenta el reclamo: le da el texto a la persona para que lo
    # presente en su propio navegador, con su propia ClaveÚnica.
    assert html =~ "Copiar reclamo"
    assert html =~ "Abrir portal SERNAC"
    refute html =~ "SIM-", "no debería inventar un folio"

    allow_agents_db_access()

    html =
      view
      |> form("form", %{"folio" => "R2026W11298159"})
      |> render_submit()

    assert html =~ "Folio guardado"
    assert html =~ "R2026W11298159"
  end

  test "un folio inválido no avanza de paso y explica qué pasó", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view |> form("form", %{"relato" => "algo pasó"}) |> render_submit()
    completar_datos_faltantes(view)
    view |> element("button", "Aprobar texto") |> render_click()

    allow_agents_db_access()
    html = view |> form("form", %{"folio" => "R12"}) |> render_submit()

    assert html =~ "corto"
    assert html =~ "Copiar reclamo", "debe seguir en el paso de presentar"
  end

  test "la conversación conserva lo que escribió la persona y la respuesta del asistente",
       %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")
    assert html =~ "Te ayudo a preparar un reclamo ante el SERNAC"

    html =
      view
      |> form("form", %{"relato" => "Me cobraron dos veces el mismo plan"})
      |> render_submit()

    assert html =~ "Me cobraron dos veces el mismo plan"
    assert html =~ "¿Cuál es el nombre de la empresa?"
  end

  test "el progreso avanza de paso según el estado del agente", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")
    # Sin datos aún: solo el primer paso viene marcado.
    assert contar_pasos_activos(html) == 1

    html =
      view
      |> form("form", %{"relato" => "algo pasó"})
      |> render_submit()

    assert contar_pasos_activos(html) == 2
  end

  defp contar_pasos_activos(html) do
    html |> String.split("step-primary") |> length() |> Kernel.-(1)
  end

  test "pedir cambios vuelve a pedir el relato", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> form("form", %{"relato" => "algo pasó"})
    |> render_submit()

    completar_datos_faltantes(view)

    html = view |> element("button", "Pedir cambios") |> render_click()

    assert html =~ "Contanos qué pasó"
  end
end
