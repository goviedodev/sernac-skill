defmodule Sernac.FormulariosTest do
  @moduledoc """
  Fija la decisión central del agente: qué le falta preguntar.

  Usa el formulario de prueba en `test/support/fixtures/formularios/` (ver
  `config/test.exs`), no el schema real del portal — así estos tests siguen siendo sobre la
  lógica y no se rompen cuando SERNAC cambie su formulario.
  """
  use ExUnit.Case, async: true

  alias Sernac.Formularios

  @mercado "Mercado de prueba"

  defp claves(campos), do: Enum.map(campos, &Formularios.clave/1)

  describe "campos/1" do
    test "carga el schema destilado del mercado" do
      assert length(Formularios.campos(@mercado)) == 7
    end

    # Solo se descubrió un mercado del portal; el resto tiene que degradar sin romper el
    # flujo conversacional.
    test "un mercado sin schema devuelve lista vacía en vez de reventar" do
      assert Formularios.campos("Mercado Que No Existe") == []
      assert Formularios.campos(nil) == []
    end
  end

  describe "obligatorios/1" do
    test "solo los marcados con asterisco en el portal" do
      assert length(Formularios.obligatorios(@mercado)) == 6
      refute "boletaHecho" in claves(Formularios.obligatorios(@mercado))
    end
  end

  describe "faltantes/2" do
    test "pregunta lo que el relato no puede dar" do
      assert claves(Formularios.faltantes(@mercado)) == [
               "medioPago",
               "numCliente",
               "campoSoloConId"
             ]
    end

    # El valor de estos campos sale de lo que la conversación ya recolectó; preguntarlos
    # sería pedirle dos veces el mismo dato a la persona.
    test "no pregunta los campos que se derivan de la conversación" do
      faltantes = claves(Formularios.faltantes(@mercado))

      refute "nombreEmpresa" in faltantes
      refute "fechaHecho" in faltantes
    end

    # Lo autocompleta el portal al buscar la empresa en su catálogo.
    test "no pregunta lo que completa el propio portal" do
      refute "nombreEmpresaCompleto" in claves(Formularios.faltantes(@mercado))
    end

    test "no vuelve a preguntar lo ya respondido" do
      faltantes = claves(Formularios.faltantes(@mercado, %{"medioPago" => "3"}))

      refute "medioPago" in faltantes
      assert "numCliente" in faltantes
    end

    test "una respuesta vacía no cuenta como respondida" do
      assert "medioPago" in claves(Formularios.faltantes(@mercado, %{"medioPago" => ""}))
    end

    test "sin schema no hay nada que preguntar" do
      assert Formularios.faltantes("Mercado Que No Existe") == []
    end
  end

  describe "siguiente_faltante/2" do
    test "devuelve uno por vez, en el orden del formulario" do
      assert %{"name" => "medioPago"} = Formularios.siguiente_faltante(@mercado)
    end

    test "avanza al próximo a medida que se responden" do
      assert %{"name" => "numCliente"} =
               Formularios.siguiente_faltante(@mercado, %{"medioPago" => "3"})
    end

    test "nil cuando ya no falta ninguno" do
      respondidos = %{"medioPago" => "3", "numCliente" => "123", "campoSoloConId" => "x"}

      assert Formularios.siguiente_faltante(@mercado, respondidos) == nil
    end
  end

  describe "clave/1" do
    # Varios campos reales del portal (p. ej. "Sucursal") no traen `name`, solo `id`.
    test "cae al id cuando el campo no tiene name" do
      assert Formularios.clave(%{"name" => nil, "id" => "soloId"}) == "soloId"
      assert Formularios.clave(%{"name" => "", "id" => "soloId"}) == "soloId"
      assert Formularios.clave(%{"name" => "elName", "id" => "elId"}) == "elName"
      assert Formularios.clave(%{"name" => nil, "id" => nil}) == nil
    end
  end

  describe "slug/1" do
    test "produce un nombre de archivo estable, sin acentos ni espacios" do
      assert Formularios.slug("Servicios básicos") == "servicios-basicos"
      assert Formularios.slug("Telecomunicaciones") == "telecomunicaciones"
    end
  end
end
