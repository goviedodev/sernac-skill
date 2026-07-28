defmodule Sernac.Actions.ResponderCampoPortalTest do
  @moduledoc """
  Cubre el tramo de preguntas que nace del formulario del portal, no del relato.

  Usa el formulario de prueba de `test/support/fixtures/formularios/` (ver
  `config/test.exs`), cuyos campos preguntables son, en orden: `medioPago` (lista cerrada),
  `numCliente` (texto libre) y `campoSoloConId` (texto libre, sin atributo `name`).
  """
  use ExUnit.Case, async: false

  alias Sernac.Actions.Aprobar
  alias Sernac.Actions.ResponderCampoPortal

  @mercado "Mercado de prueba"

  @medio_pago %{
    "name" => "medioPago",
    "id" => "medioPago",
    "tag" => "select",
    "etiqueta" => "¿Qué medio de pago utilizó?",
    "obligatorio" => true,
    "opciones" => [
      %{"valor" => "1", "texto" => "Efectivo"},
      %{"valor" => "3", "texto" => "Tarjeta de crédito bancaria"},
      %{"valor" => "12", "texto" => "No pagué nada"}
    ]
  }

  @num_cliente %{
    "name" => "numCliente",
    "id" => "numCliente",
    "tag" => "input",
    "etiqueta" => "N° de cliente",
    "obligatorio" => true,
    "opciones" => []
  }

  defp context(campo, datos_portal \\ %{}) do
    %{
      state: %{
        datos: %{mercado: @mercado, empresa: "Movistar"},
        texto: "Reclamo ya redactado y aprobado.",
        datos_portal: datos_portal,
        campo_portal_pendiente: campo
      }
    }
  end

  setup do
    on_exit(fn -> File.rm(Aprobar.ruta_pendiente()) end)
    :ok
  end

  describe "campos de texto libre" do
    test "guarda la respuesta tal cual y pasa al próximo campo" do
      assert {:ok,
              %{step: :pidiendo_dato_portal, datos_portal: datos, campo_portal_pendiente: proximo}} =
               ResponderCampoPortal.run(
                 %{respuesta: "12345678"},
                 context(@num_cliente, %{"medioPago" => "3"})
               )

      assert datos["numCliente"] == "12345678"
      assert proximo["id"] == "campoSoloConId"
    end

    test "una respuesta vacía vuelve a preguntar el mismo campo" do
      assert {:ok, %{step: :pidiendo_dato_portal, campo_portal_pendiente: campo}} =
               ResponderCampoPortal.run(%{respuesta: "   "}, context(@num_cliente))

      assert campo["name"] == "numCliente"
      assert campo["aviso"] =~ "Necesito una respuesta"
    end
  end

  describe "campos de lista cerrada" do
    # Cuando la persona elige del desplegable, la UI manda el valor exacto del portal: no
    # hace falta gastar una llamada al LLM.
    test "acepta el valor exacto sin pasar por el LLM" do
      assert {:ok, %{datos_portal: datos}} =
               ResponderCampoPortal.run(%{respuesta: "3"}, context(@medio_pago))

      assert datos["medioPago"] == "3"
    end

    # Esto es lo que separa a un agente de un formulario: la persona escribe con sus
    # palabras y el agente lo traduce al valor que el portal acepta.
    test "traduce una respuesta en lenguaje natural al valor del portal" do
      assert {:ok, %{datos_portal: datos}} =
               ResponderCampoPortal.run(%{respuesta: "pagué en efectivo"}, context(@medio_pago))

      assert datos["medioPago"] == "1"
    end

    # Un reclamo es una gestión legal: antes que registrar un dato inventado a nombre de la
    # persona, se le vuelve a preguntar.
    test "si no puede mapearla, vuelve a preguntar en vez de elegir cualquiera" do
      assert {:ok,
              %{step: :pidiendo_dato_portal, datos_portal: datos, campo_portal_pendiente: campo}} =
               ResponderCampoPortal.run(%{respuesta: "no me acuerdo"}, context(@medio_pago))

      refute Map.has_key?(datos, "medioPago")
      assert campo["name"] == "medioPago"
      assert campo["aviso"] =~ "Efectivo"
    end
  end

  describe "fin del cuestionario" do
    test "cuando ya no falta nada, deja el reclamo listo para presentar" do
      respondidos = %{"medioPago" => "3", "campoSoloConId" => "x"}

      assert {:ok, %{step: :para_presentar, campo_portal_pendiente: nil}} =
               ResponderCampoPortal.run(
                 %{respuesta: "12345678"},
                 context(@num_cliente, respondidos)
               )
    end

    test "el archivo que consume mix sernac.presentar incluye los campos del portal" do
      respondidos = %{"medioPago" => "3", "campoSoloConId" => "x"}

      {:ok, _} =
        ResponderCampoPortal.run(%{respuesta: "12345678"}, context(@num_cliente, respondidos))

      contenido = Aprobar.ruta_pendiente() |> File.read!() |> Jason.decode!()

      assert contenido["campos_portal"]["numCliente"] == "12345678"
      assert contenido["campos_portal"]["medioPago"] == "3"
      assert contenido["mercado"] == @mercado
    end
  end

  # Un campo sin `name` (varios del portal real son así) tiene que poder responderse igual.
  test "un campo que solo trae id se guarda bajo su id" do
    campo = %{"name" => nil, "id" => "campoSoloConId", "tag" => "input", "opciones" => []}
    respondidos = %{"medioPago" => "3", "numCliente" => "1"}

    assert {:ok, %{datos_portal: datos}} =
             ResponderCampoPortal.run(%{respuesta: "un valor"}, context(campo, respondidos))

    assert datos["campoSoloConId"] == "un valor"
  end
end
