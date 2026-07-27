defmodule Sernac.LLMTest do
  use ExUnit.Case, async: true

  alias Sernac.LLM

  test "campo_faltante/1 devuelve el primer campo vacío en orden" do
    assert LLM.campo_faltante(%{}) == :empresa
    assert LLM.campo_faltante(%{empresa: "Movistar"}) == :producto
    assert LLM.campo_faltante(%{empresa: "", producto: "x"}) == :empresa
  end

  test "campo_faltante/1 devuelve nil cuando están todos los campos" do
    completos = %{
      empresa: "Movistar",
      producto: "Plan",
      fecha: "hoy",
      descripcion: "algo",
      solicitud: "reembolso",
      monto: 0
    }

    assert LLM.campo_faltante(completos) == nil
  end

  test "pregunta_para/1 tiene una pregunta para cada campo" do
    for campo <- LLM.campos() do
      assert is_binary(LLM.pregunta_para(campo))
    end
  end

  test "client/0 usa Sernac.LLM.MockClient en :test" do
    assert LLM.client() == Sernac.LLM.MockClient
  end
end
