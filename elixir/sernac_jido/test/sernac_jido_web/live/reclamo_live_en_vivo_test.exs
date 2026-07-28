defmodule SernacWeb.ReclamoLiveEnVivoTest do
  @moduledoc """
  La presentación con el navegador, vista desde la pantalla.

  Es lo que la Fase A no podía hacer: la persona aprieta un botón y ve avanzar el trámite
  sin que la pantalla se cuelgue, porque lo que ocurre en el navegador llega por PubSub y
  no por la respuesta de un `call`.

  El navegador lo emula `priv/scripts/eco_canal.js` (mismo protocolo, sin Playwright).
  `async: false` porque se configura el script con `Application.put_env/3`.
  """
  use SernacWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ecto.Adapters.SQL.Sandbox
  alias Sernac.Actions.Aprobar

  setup do
    pid = Sandbox.start_owner!(Sernac.Repo, shared: true)
    Application.put_env(:sernac_jido, :mock_mercado, "Mercado de prueba")
    File.write!(Aprobar.ruta_pendiente(), Jason.encode!(%{mercado: "x", texto: "y"}))

    on_exit(fn ->
      Application.delete_env(:sernac_jido, :mock_mercado)
      Application.delete_env(:sernac_jido, :presentacion_script)
      File.rm(Aprobar.ruta_pendiente())
      Sandbox.stop_owner(pid)
    end)

    :ok
  end

  defp usar_emulador(args),
    do: Application.put_env(:sernac_jido, :presentacion_script, {"eco_canal.js", args})

  # Recorre la conversación hasta tener el botón de presentar a la vista.
  defp hasta_presentar(view) do
    view |> form("form", %{"relato" => "Me cobraron de más"}) |> render_submit()
    for _ <- 1..5, do: view |> form("form", %{"respuesta" => "dato de prueba"}) |> render_submit()
    view |> element("button", "Aprobar texto") |> render_click()
    # Los tres campos del formulario de prueba.
    view |> form("form", %{"respuesta" => "1"}) |> render_submit()
    view |> form("form", %{"respuesta" => "123"}) |> render_submit()
    view |> form("form", %{"respuesta" => "x"}) |> render_submit()
  end

  # El estado llega por PubSub, asincrónico: se reintenta hasta que el HTML lo refleje.
  defp esperar_html(view, texto, intentos \\ 50) do
    html = render(view)

    cond do
      html =~ texto -> html
      intentos == 0 -> flunk("nunca apareció #{inspect(texto)} en la pantalla")
      true -> Process.sleep(100) && esperar_html(view, texto, intentos - 1)
    end
  end

  test "el botón aparece recién cuando el reclamo está listo", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html = hasta_presentar(view)

    assert html =~ "Presentar mi reclamo"
  end

  # El emulador que se detiene a preguntar, no el que termina de una: con ese último el
  # recorrido pasa a `:listo` tan rápido que el avance intermedio no se alcanza a observar.
  test "al presentar, la pantalla muestra el avance sin quedarse colgada", %{conn: conn} do
    usar_emulador([])
    {:ok, view, _html} = live(conn, ~p"/")
    hasta_presentar(view)

    html = view |> element("button", "Presentar mi reclamo") |> render_click()

    # La respuesta al clic vuelve enseguida, antes de que el navegador haya hecho nada:
    # es lo que prueba que la pantalla no quedó bloqueada esperándolo.
    assert html =~ "Escribí tu RUT y tu ClaveÚnica"

    # …y el avance va apareciendo después, por PubSub.
    assert esperar_html(view, "abrir portal consumidor")
  end

  test "el folio llega solo a la pantalla y queda guardado", %{conn: conn} do
    usar_emulador(["--sin-respuesta"])
    {:ok, view, _html} = live(conn, ~p"/")
    hasta_presentar(view)

    view |> element("button", "Presentar mi reclamo") |> render_click()

    assert esperar_html(view, "R2026SINPREGUNTA")
    assert [%{folio: "R2026SINPREGUNTA"}] = Ash.read!(Sernac.Reclamos.Reclamo)
  end

  # El caso que justifica todo el canal: el portal pide algo que la conversación no previó.
  test "si el navegador pregunta algo, la pantalla lo pregunta y la respuesta lo destraba",
       %{conn: conn} do
    usar_emulador([])
    {:ok, view, _html} = live(conn, ~p"/")
    hasta_presentar(view)

    view |> element("button", "Presentar mi reclamo") |> render_click()

    assert esperar_html(view, "El navegador está esperando este dato")
    assert render(view) =~ "¿Qué medio de pago utilizó?"

    view |> form("form", %{"respuesta" => "3"}) |> render_submit()

    assert esperar_html(view, "R2026W11298159")
  end
end
