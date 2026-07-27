defmodule Sernac.Browser.Bridge do
  @moduledoc """
  Puente entre Elixir y los scripts de Playwright que viven en `priv/scripts`.

  Convención con los scripts de Node:

    * **stdout** lleva únicamente el JSON del resultado, que es lo que se decodifica acá.
    * **stderr** queda heredado del proceso padre, así el progreso del script se ve en
      vivo en la terminal mientras corre (importante: el flujo del navegador se detiene
      esperando que la persona escriba sus credenciales, y necesita ver esas
      instrucciones en el momento).

  `System.cmd/3` no tiene opción de timeout — bloquea hasta que el script termina. Es
  lo adecuado para los scripts interactivos que se corren desde una tarea de Mix, donde
  el navegador espera minutos a que la persona resuelva login, captcha o 2FA. Si más
  adelante hace falta invocar esto desde el flujo web, hay que envolverlo en un `Task`
  con `Task.yield/2` en vez de llamarlo directo desde el LiveView.

  Ningún script recibe credenciales: el RUT y la clave de ClaveÚnica los escribe la
  persona en el navegador real.
  """

  require Logger

  @doc """
  Corre un script de `priv/scripts` y decodifica su salida JSON.

  Devuelve `{:ok, resultado}` si el script terminó con código 0 y su stdout es JSON
  válido, o `{:error, motivo}` en cualquier otro caso. Un script que falla igual suele
  emitir JSON útil (con los pasos que sí funcionaron), así que el motivo incluye ese
  cuerpo cuando se pudo decodificar.
  """
  @spec ejecutar(String.t(), [String.t()]) :: {:ok, map()} | {:error, term()}
  def ejecutar(script, args \\ []) do
    directorio = directorio_scripts()

    with :ok <- verificar_dependencias(directorio),
         :ok <- verificar_script(directorio, script) do
      Logger.info("Sernac.Browser: ejecutando #{script}…")

      "node"
      |> System.cmd([script | args], cd: directorio)
      |> interpretar()
    end
  end

  defp interpretar({salida, 0}), do: decodificar(salida)

  # Un script que termina mal igual suele dejar en stdout el detalle de lo que sí logró
  # (los pasos que corrieron, las pantallas que alcanzó a inventariar). Se conserva.
  defp interpretar({salida, codigo}) do
    case decodificar(salida) do
      {:ok, cuerpo} -> {:error, {:script_fallo, codigo, cuerpo}}
      {:error, _} -> {:error, {:script_fallo, codigo, salida}}
    end
  end

  @doc "Ruta absoluta a `priv/scripts`."
  @spec directorio_scripts() :: String.t()
  def directorio_scripts, do: Application.app_dir(:sernac_jido, "priv/scripts")

  @doc """
  Verifica que las dependencias de Node estén instaladas.

  Se chequea antes de invocar el script para poder dar una instrucción accionable en vez
  de un error de `require` de Node.
  """
  @spec verificar_dependencias(String.t()) :: :ok | {:error, {:faltan_dependencias, String.t()}}
  def verificar_dependencias(directorio \\ directorio_scripts()) do
    if File.dir?(Path.join(directorio, "node_modules/playwright")) do
      :ok
    else
      {:error,
       {:faltan_dependencias,
        "Falta instalar Playwright. Corré:\n\n    cd #{directorio} && npm install\n"}}
    end
  end

  # Chequear antes de invocar node evita un stack trace de MODULE_NOT_FOUND en stderr
  # y devuelve un error que el llamador puede leer.
  defp verificar_script(directorio, script) do
    if File.regular?(Path.join(directorio, script)) do
      :ok
    else
      {:error, {:script_inexistente, script}}
    end
  end

  defp decodificar(""), do: {:error, :sin_salida}

  defp decodificar(salida) do
    case Jason.decode(salida) do
      {:ok, mapa} -> {:ok, mapa}
      {:error, _} -> {:error, {:json_invalido, String.slice(salida, 0, 500)}}
    end
  end
end
