defmodule Sernac.Browser.SubmitReclamoTest do
  @moduledoc """
  Ejercita `valorPara`/`llenarReclamo` de `priv/scripts/submit_reclamo.js` contra la
  misma página local que usa `bridge_test.exs`, sin tocar el portal real del SERNAC.

  Es la parte de mayor riesgo de `submit_reclamo.js` (ver ARCHITECTURE.md, "Por qué
  primero descubrir y no automatizar directo"): para un mercado sin descubrir todavía, el
  llenado depende de asociar cada dato a su campo por la etiqueta — más frágil que el
  mapeo por nombre real que usa un mercado ya verificado (CAMPOS_VERIFICADOS, ver
  submit_reclamo.js). Por eso el mercado de prueba es "Otros" y no "Telecomunicaciones":
  ese último ya tiene mapeo verificado y saltaría a propósito el respaldo por etiqueta que
  este test ejercita. Fija ese comportamiento contra una página que no cambia sin que el
  equipo se entere.
  """
  use ExUnit.Case, async: true

  alias Sernac.Browser.Bridge

  @moduletag :browser

  @fixture Path.expand("../../support/fixtures/formulario_ejemplo.html", __DIR__)

  setup do
    entrada = %{
      mercado: "Otros",
      datos: %{
        empresa: "Movistar",
        producto: "Plan celular",
        fecha: "25/07/2026",
        monto: 15_000,
        solicitud: "Devolución del cobro indebido",
        descripcion: "esto NO debería terminar en el formulario, va el texto redactado"
      },
      texto: "Reclamo formal ya redactado y aprobado por la persona."
    }

    ruta_entrada =
      Path.join(
        System.tmp_dir!(),
        "submit_reclamo_test_#{System.unique_integer([:positive])}.json"
      )

    File.write!(ruta_entrada, Jason.encode!(entrada))
    on_exit(fn -> File.rm(ruta_entrada) end)

    assert {:ok, resultado} = Bridge.ejecutar("llenar_archivo.js", [@fixture, ruta_entrada])
    assert resultado["ok"], "el script no pudo llenar la página: #{inspect(resultado["motivo"])}"

    %{tocados: resultado["tocados"], saltados: resultado["saltados"]}
  end

  defp tocado(tocados, name), do: Enum.find(tocados, &(&1["name"] == name))

  defp saltado(saltados, name_o_id),
    do: Enum.find(saltados, &(&1["name"] == name_o_id or &1["id"] == name_o_id))

  test "llena empresa y producto con los datos aprobados", %{tocados: tocados} do
    assert tocado(tocados, "empresa")["valor"] == "Movistar"
    assert tocado(tocados, "producto")["valor"] == "Plan celular"
  end

  test "convierte la fecha al formato yyyy-mm-dd que exige el <input type=date>", %{
    tocados: tocados
  } do
    assert tocado(tocados, "fecha")["valor"] == "2026-07-25"
  end

  test "llena el monto como texto plano", %{tocados: tocados} do
    assert tocado(tocados, "monto")["valor"] == "15000"
  end

  test "el campo de descripción recibe el texto redactado y aprobado, no el dato crudo", %{
    tocados: tocados
  } do
    assert tocado(tocados, "descripcion")["valor"] ==
             "Reclamo formal ya redactado y aprobado por la persona."
  end

  test "no toca el select de comunicación previa: ninguna etiqueta conocida calza", %{
    saltados: saltados
  } do
    assert saltado(saltados, "comunicacion_previa")
  end

  test "no toca el campo sin etiqueta reconocible", %{saltados: saltados} do
    assert saltado(saltados, "solo-id")
  end

  # Lo que la persona respondió en la conversación web (Sernac.Actions.ResponderCampoPortal)
  # llega acá bajo `campos_portal`, con la clave y el valor exactos del portal. Es la
  # única fuente que no se deriva ni se adivina, así que gana sobre todo lo demás.
  describe "campos respondidos en la conversación" do
    setup do
      entrada = %{
        mercado: "Otros",
        datos: %{empresa: "Movistar", producto: "Plan celular", monto: 0},
        texto: "Reclamo ya redactado.",
        campos_portal: %{
          # Un campo que ninguna heurística habría llenado.
          "comunicacion_previa" => "si",
          # Uno que la heurística SÍ habría llenado con otra cosa: acá gana la respuesta.
          "producto" => "lo que respondió la persona"
        }
      }

      ruta =
        Path.join(
          System.tmp_dir!(),
          "submit_portal_test_#{System.unique_integer([:positive])}.json"
        )

      File.write!(ruta, Jason.encode!(entrada))
      on_exit(fn -> File.rm(ruta) end)

      assert {:ok, resultado} = Bridge.ejecutar("llenar_archivo.js", [@fixture, ruta])

      assert resultado["ok"],
             "el script no pudo llenar la página: #{inspect(resultado["motivo"])}"

      %{tocados: resultado["tocados"]}
    end

    test "usa el valor del portal para un select que ninguna heurística cubría", %{
      tocados: tocados
    } do
      assert tocado(tocados, "comunicacion_previa")["valor"] == "Sí"
    end

    test "una respuesta de la persona gana sobre el valor derivado", %{tocados: tocados} do
      assert tocado(tocados, "producto")["valor"] == "lo que respondió la persona"
    end
  end
end
