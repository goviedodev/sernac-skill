defmodule SernacWeb.Layouts do
  @moduledoc """
  Layouts de la aplicación.

  El layout `app/1` arma el marco común (barra superior con la marca y el selector de
  temas, contenido, y pie con la aclaración legal). Todo el color sale de los tokens
  semánticos de daisyUI (`base-100`, `primary`, `base-content`, ...), nunca de colores
  fijos, para que cualquiera de los temas de `@themes` se vea bien sin tocar el markup.
  """
  use SernacWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Temas disponibles, con el nombre legible que ve la persona usuaria.

  `id` es el valor que va en `<html data-theme>`: "light" y "dark" son los temas propios
  de la marca (definidos en `assets/css/app.css`), el resto vienen de daisyUI y se
  habilitan en el bloque `@plugin "daisyui"` de ese mismo archivo. "system" no es un tema
  en sí: sigue la preferencia del sistema operativo y se resuelve a claro u oscuro.
  """
  def themes do
    [
      %{
        id: "system",
        nombre: "Sistema",
        detalle: "Según tu equipo",
        icono: "hero-computer-desktop"
      },
      %{id: "light", nombre: "Claro", detalle: "Diurno, cálido", icono: "hero-sun"},
      %{id: "dark", nombre: "Oscuro", detalle: "Nocturno, sobrio", icono: "hero-moon"},
      %{id: "night", nombre: "Noche", detalle: "Azul profundo", icono: "hero-star"},
      %{
        id: "corporate",
        nombre: "Corporativo",
        detalle: "Formal, claro",
        icono: "hero-building-office"
      },
      %{id: "nord", nombre: "Nórdico", detalle: "Frío, suave", icono: "hero-cube-transparent"},
      %{id: "sunset", nombre: "Atardecer", detalle: "Cálido, oscuro", icono: "hero-fire"},
      %{id: "winter", nombre: "Invierno", detalle: "Muy claro", icono: "hero-sparkles"},
      %{id: "dim", nombre: "Tenue", detalle: "Oscuro suave", icono: "hero-light-bulb"}
    ]
  end

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <div class="flex min-h-screen flex-col bg-base-200/40">
      <header class="sticky top-0 z-30 border-b border-base-300 bg-base-100/85 backdrop-blur">
        <div class="mx-auto flex w-full max-w-3xl items-center gap-3 px-4 py-3 sm:px-6">
          <a href="/" class="group flex items-center gap-3">
            <span class="flex size-9 items-center justify-center rounded-box bg-primary text-primary-content">
              <.icon name="hero-scale" class="size-5" />
            </span>
            <span class="flex flex-col leading-tight">
              <span class="font-semibold tracking-tight group-hover:text-primary">
                Asistente de Reclamos
              </span>
              <span class="text-xs text-base-content/60">
                Prepara tu reclamo al SERNAC
              </span>
            </span>
          </a>

          <div class="ml-auto">
            <.theme_picker />
          </div>
        </div>
      </header>

      <main class="mx-auto w-full max-w-3xl flex-1 px-4 py-8 sm:px-6 sm:py-12">
        {render_slot(@inner_block)}
      </main>

      <footer class="border-t border-base-300 bg-base-100">
        <div class="mx-auto w-full max-w-3xl px-4 py-6 sm:px-6">
          <p class="text-xs leading-relaxed text-base-content/60">
            <span class="font-medium text-base-content/75">Herramienta no oficial.</span>
            Sin relación con el Servicio Nacional del Consumidor. Te ayuda a redactar y
            presentar tu propio reclamo; no reemplaza asesoría legal.
          </p>
        </div>
      </footer>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Selector de temas.

  Cada opción despacha `phx:set-theme`; el script de `root.html.heex` escribe
  `data-theme` en `<html>` y lo recuerda en `localStorage`. La opción activa se marca
  desde CSS (ver el bloque `[data-theme-option=...]` en `assets/css/app.css`), así que
  no hace falta estado en el servidor ni un round-trip para cambiar de tema.

  El menú queda abierto al elegir (daisyUI lo abre con `:focus-within` y el foco sigue
  adentro): es a propósito, permite ir probando temas y verlos aplicarse al instante.
  Se cierra al hacer clic fuera.
  """
  def theme_picker(assigns) do
    assigns = assign(assigns, :themes, themes())

    ~H"""
    <div class="dropdown dropdown-end">
      <button tabindex="0" class="btn btn-ghost btn-sm gap-2" aria-label="Cambiar tema">
        <.icon name="hero-swatch" class="size-4" />
        <span class="hidden sm:inline">Tema</span>
        <.icon name="hero-chevron-down" class="size-3 opacity-60" />
      </button>

      <ul
        tabindex="0"
        class="dropdown-content z-40 mt-2 w-60 rounded-box border border-base-300 bg-base-100 p-2 shadow-lg"
      >
        <li class="px-2 pb-2 pt-1 text-xs font-medium uppercase tracking-wide text-base-content/50">
          Apariencia
        </li>
        <li :for={tema <- @themes}>
          <button
            data-theme-option={tema.id}
            data-phx-theme={tema.id}
            phx-click={JS.dispatch("phx:set-theme")}
            class="flex w-full items-center gap-3 rounded-field px-2 py-2 text-left hover:bg-base-200"
          >
            <.icon name={tema.icono} class="size-4 shrink-0 text-base-content/70" />
            <span class="flex flex-col leading-tight">
              <span class="text-sm">{tema.nombre}</span>
              <span class="text-xs text-base-content/50">{tema.detalle}</span>
            </span>
          </button>
        </li>
      </ul>
    </div>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end
