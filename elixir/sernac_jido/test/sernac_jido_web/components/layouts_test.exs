defmodule SernacWeb.LayoutsTest do
  use ExUnit.Case, async: true

  alias SernacWeb.Layouts

  test "cada tema declara nombre legible, detalle e ícono" do
    for tema <- Layouts.themes() do
      assert is_binary(tema.id) and tema.id != ""
      assert is_binary(tema.nombre) and tema.nombre != ""
      assert is_binary(tema.detalle) and tema.detalle != ""
      assert String.starts_with?(tema.icono, "hero-")
    end
  end

  test "incluye 'system' y los dos temas propios de la marca" do
    ids = Enum.map(Layouts.themes(), & &1.id)

    assert "system" in ids
    assert "light" in ids
    assert "dark" in ids
  end

  test "no hay ids de tema repetidos" do
    ids = Enum.map(Layouts.themes(), & &1.id)

    assert ids == Enum.uniq(ids)
  end

  # Cada id (salvo "system", que se resuelve en el navegador) tiene que estar habilitado
  # en app.css: como tema propio o en la lista del plugin de daisyUI. Si se agrega un tema
  # acá y se olvida el CSS, la opción aparecería en el menú sin efecto visible.
  test "todo tema del selector está habilitado en app.css" do
    css = File.read!(Path.join(__DIR__, "../../../assets/css/app.css"))

    for %{id: id} <- Layouts.themes(), id != "system" do
      assert css =~ id, "el tema #{id} no está habilitado en assets/css/app.css"
    end
  end
end
