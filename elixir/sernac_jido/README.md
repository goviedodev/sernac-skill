# Sernac Jido

Asistente conversacional (Phoenix LiveView + [Jido](https://hexdocs.pm/jido) + LLM) para
redactar un reclamo ante el SERNAC (Servicio Nacional del Consumidor de Chile), y
automatización real con Playwright para presentarlo en el portal — pensados para correr
**en tu propia máquina**, no como un servicio público compartido. Ver "¿Por qué no hay una
versión pública hosteada?" más abajo para el motivo.

## Qué hace

1. Conversás con el asistente: contás qué pasó y te pregunta lo que falte (empresa, fecha,
   monto, etc.).
2. Un LLM (Google Gemini) redacta el texto formal del reclamo y lo aprobás o pedís cambios.
3. **Te pregunta lo que el formulario del SERNAC exige y tu relato no mencionó.** Nadie
   cuenta espontáneamente con qué medio de pago pagó o cuál es su N° de cliente, pero el
   portal los pide como obligatorios. Podés contestar con tus palabras ("con la tarjeta del
   banco") y el agente lo traduce a la opción exacta que acepta el portal.
4. Apretás "Presentar mi reclamo": se abre un navegador, escribís tu RUT y tu ClaveÚnica
   ahí, y desde ese momento el agente sigue solo — elige la categoría, llena el formulario
   y lo envía, **contándote en la pantalla lo que va haciendo**. Si el portal pide algo que
   no habían hablado, te pregunta ahí mismo y sigue con tu respuesta. El folio se guarda
   solo.

Si preferís hacerlo vos, la pantalla también te da el texto para copiar, el link al portal
y un campo para pegar el folio a mano.

## Instalación

Necesitás Elixir `~> 1.17`, Docker (para Postgres) y Node.js (para la automatización con
Playwright).

```bash
# 1. Postgres local, vía Docker
docker compose up -d

# 2. Dependencias de Elixir + assets (tailwind/esbuild) — compila el proyecto
mix setup

# 3. Base de datos
mix ecto.create
mix ecto.migrate

# 4. Dependencias de Node para la automatización del portal (Playwright)
cd priv/scripts && npm install && cd ../..

# 5. Key del LLM que redacta el texto del reclamo (sin esto no hay redacción real)
export GOOGLE_API_KEY=tu-api-key-de-google-ai-studio
```

### Variables de entorno

| Variable | Para qué | Default si no la seteás |
|---|---|---|
| `GOOGLE_API_KEY` | Redactar el texto del reclamo con Gemini | — (requerida para usar el LLM real; `mix test` usa un mock) |
| `POSTGRES_USER` / `POSTGRES_PASSWORD` / `POSTGRES_DB` | Credenciales del Postgres de `docker-compose.yml` | `sernac` / `sernac_dev_2026` / `sernac_reclamos_dev` |
| `POSTGRES_HOST` | Host del Postgres | `localhost` |
| `POSTGRES_PORT` | Puerto del Postgres. `docker-compose.yml` expone `5433` por default para no chocar con otro Postgres que ya esté usando el `5432` de tu máquina — cambialo (en ambos lados) si te sirve otro puerto. | `5433` |

## Uso

```bash
mix phx.server
```

Abrí [`localhost:4000`](http://localhost:4000) y hacé todo desde ahí, incluido presentar
el reclamo.

### Comandos de terminal

```bash
mix sernac.presentar   # presenta el reclamo ya aprobado (sin el avance en vivo de la web)
mix sernac.descubrir   # recorre el portal y anota la estructura real de cada formulario
mix sernac.schema      # destila ese descubrimiento al schema versionado de priv/formularios/
```

`mix help <comando>` para el detalle de cada uno. También existe
`mix sernac.experimento_llenado`, que llena un formulario con datos de PRUEBA sin enviar.

Todos los que abren navegador necesitan una sesión gráfica (`$DISPLAY`) en la máquina donde
corren: el navegador tiene que ser visible para que escribas tu RUT y tu clave.

### Cuando SERNAC cambie su formulario

El agente sabe qué preguntar porque tiene el mapa del formulario en
`priv/formularios/<mercado>.json`. Si el portal cambia, se regenera así:

```bash
mix sernac.descubrir --solo "Telecomunicaciones"   # abre el navegador, hacés login
mix sernac.schema                                   # destila el schema versionable
git diff priv/formularios/                          # el cambio queda a la vista
```

El descubrimiento crudo (`priv/scripts/descubrimiento.json`) **no se commitea**: trae datos
de tu sesión. El schema destilado sí — es el contrato del formulario.

## ¿Por qué no hay una versión pública hosteada?

La pregunta natural es: ¿por qué no publicar esto en un servidor para que cualquiera lo
use desde una URL, sin instalar nada? Porque la parte que automatiza el portal **no puede
correr ahí** sin comprometer algo que no vale la pena comprometer:

- `mix sernac.presentar` necesita abrir un navegador visible y que una persona escriba su
  RUT y su ClaveÚnica en él. En un servidor no hay a quién mostrarle esa ventana — la
  única forma de que "funcione para cualquiera" sería que el servidor capturara el
  usuario y la clave de cada visitante para loguearse por ellos.
- ClaveÚnica es la identidad digital nacional de Chile (SII, Registro Civil, Fonasa,
  bancos). Un servidor que la recibe y la reenvía a un agente automatizado, aunque sea
  con buena intención, es estructuralmente lo mismo que un sitio de phishing: junta
  usuario+clave de un sistema estatal para actuar en nombre de la persona. Una sola
  brecha (una inyección, un log mal configurado, una dependencia comprometida) expondría
  la identidad completa de todos los que lo hayan usado — no solo su reclamo SERNAC.
  Automatizar ese login a nombre de terceros y a escala tampoco respeta los términos del
  portal ni de ClaveÚnica.
- Por eso `Sernac.Actions.Aprobar` (la parte que corre en el proceso web) solo deja el
  reclamo aprobado listo en disco — nunca toca un navegador ni ve una credencial. La
  automatización real vive en `priv/scripts/submit_reclamo.js` + `mix sernac.presentar`,
  invocada a mano, en tu propia terminal, con tu propia sesión gráfica.

**La forma correcta de que esto le sirva a cualquiera, no solo a vos:** que cada persona
corra su propia instancia en su propia máquina (estos mismos pasos de instalación), en vez
de depender de un servidor compartido. Las credenciales nunca salen de la máquina de cada
uno. Empaquetar esto como un CLI instalable (`npx ...`) para bajar esa fricción es un paso
pendiente, no algo que exista todavía.

## Tests

```bash
mix test                    # suite completa, sin tocar el portal real
mix test --include browser  # incluye los tests que ejercitan Playwright contra páginas
                             # locales de prueba (nunca el portal real de SERNAC)
```

## Learn more

* Official website: https://www.phoenixframework.org/
* Guides: https://phoenix.hexdocs.pm/overview.html
* Docs: https://phoenix.hexdocs.pm
* Forum: https://elixirforum.com/c/phoenix-forum
* Source: https://github.com/phoenixframework/phoenix
