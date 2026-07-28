defmodule Sernac.Browser.BridgeTest do
  @moduledoc """
  Ejercita el puente Elixir↔Node y la lógica de extracción de `priv/scripts/inventario.js`
  contra una página local, sin tocar el portal real del SERNAC ni necesitar credenciales.

  Los tests marcados `:browser` levantan Chromium de verdad: se excluyen por defecto
  (ver `test/test_helper.exs`) y se corren con `mix test --include browser`.
  """
  use ExUnit.Case, async: true

  alias Sernac.Browser.Bridge

  @fixture Path.expand("../../support/fixtures/formulario_ejemplo.html", __DIR__)

  describe "verificar_dependencias/1" do
    test "explica cómo instalar cuando falta Playwright" do
      assert {:error, {:faltan_dependencias, mensaje}} =
               Bridge.verificar_dependencias("/directorio/que/no/existe")

      assert mensaje =~ "npm install"
    end

    test "pasa cuando Playwright está instalado" do
      case Bridge.verificar_dependencias() do
        :ok -> assert true
        {:error, {:faltan_dependencias, _}} -> flunk("corré: cd priv/scripts && npm install")
      end
    end
  end

  describe "ejecutar/2" do
    test "avisa que el script no existe sin llegar a invocar node" do
      assert {:error, {:script_inexistente, "script_que_no_existe.js"}} =
               Bridge.ejecutar("script_que_no_existe.js")
    end
  end

  describe "inventario de una página real (Chromium)" do
    @describetag :browser

    setup do
      assert {:ok, datos} = Bridge.ejecutar("inventariar_archivo.js", [@fixture])
      assert datos["ok"], "el script no pudo inventariar la página: #{inspect(datos["motivo"])}"

      %{campos: datos["campos"], clickeables: datos["clickeables"]}
    end

    test "encuentra los campos visibles del formulario", %{campos: campos} do
      nombres = Enum.map(campos, & &1["name"])

      assert "empresa" in nombres
      assert "producto" in nombres
      assert "descripcion" in nombres
      assert "comunicacion_previa" in nombres
    end

    test "descarta los campos ocultos", %{campos: campos} do
      nombres = Enum.map(campos, & &1["name"])

      refute "token_csrf" in nombres, "un input hidden no debería aparecer"
      refute "campo_oculto" in nombres, "un campo con display:none no debería aparecer"
    end

    # El portal SERNAC oculta así sus campos condicionales: el input tiene display propio
    # normal, pero un ancestro está en display:none. Mirar solo el estilo del propio
    # elemento los daba por visibles, y el agente terminaba preguntando por campos que la
    # persona nunca ve ("Sucursal", "Canal de venta").
    test "descarta un campo cuyo contenedor está oculto", %{campos: campos} do
      nombres = Enum.map(campos, & &1["name"])

      refute "campo_en_div_oculto" in nombres,
             "un campo dentro de un contenedor display:none no debería aparecer"
    end

    test "asocia la etiqueta tanto por 'for' como por anidamiento", %{campos: campos} do
      empresa = Enum.find(campos, &(&1["name"] == "empresa"))
      producto = Enum.find(campos, &(&1["name"] == "producto"))

      assert empresa["etiqueta"] == "Empresa o proveedor"
      assert producto["etiqueta"] =~ "Producto o servicio"
    end

    test "marca los campos obligatorios", %{campos: campos} do
      empresa = Enum.find(campos, &(&1["name"] == "empresa"))
      monto = Enum.find(campos, &(&1["name"] == "monto"))

      assert empresa["required"]
      refute monto["required"]
    end

    test "lista las opciones de los select", %{campos: campos} do
      select = Enum.find(campos, &(&1["name"] == "comunicacion_previa"))

      textos = Enum.map(select["opciones"], & &1["texto"])
      assert "Sí" in textos
      assert "No" in textos
    end

    test "rescata el id cuando el campo no tiene name", %{campos: campos} do
      sin_name = Enum.find(campos, &(&1["id"] == "solo-id"))

      assert sin_name, "un campo sin name igual debe poder ubicarse por id"
      assert sin_name["name"] in [nil, ""]
    end

    test "usa aria-label cuando no hay label", %{campos: campos} do
      adjuntos = Enum.find(campos, &(&1["name"] == "adjuntos"))

      assert adjuntos["etiqueta"] == "Adjuntar documentos"
    end

    test "inventaria botones y enlaces", %{clickeables: clickeables} do
      textos = Enum.map(clickeables, & &1["texto"])

      assert "Enviar reclamo" in textos
      assert "Necesito ayuda" in textos
    end
  end
end
