import Config

# No pegarle a la red ni requerir ANTHROPIC_API_KEY al correr mix test.
config :sernac_jido, :llm_client, Sernac.LLM.MockClient

# No escribir en priv/scripts/ de verdad al correr mix test (ver Sernac.Actions.Aprobar).
config :sernac_jido,
       :reclamo_pendiente_path,
       Path.join(System.tmp_dir!(), "sernac_reclamo_pendiente_test.json")

# Los tests usan un formulario de prueba, no el schema real del portal: ese cambia cuando
# SERNAC cambia su formulario, y no queremos que eso rompa tests de lógica.
config :sernac_jido,
       :formularios_path,
       Path.expand("../test/support/fixtures/formularios", __DIR__)

# Configure your database for test.
#
# Same "sernac-skill" Docker container as dev, distinct database so tests
# never touch dev data. MIX_TEST_PARTITION lets you run tests concurrently.
config :sernac_jido, Sernac.Repo,
  username: System.get_env("POSTGRES_USER", "sernac"),
  password: System.get_env("POSTGRES_PASSWORD", "sernac_dev_2026"),
  hostname: System.get_env("POSTGRES_HOST", "localhost"),
  port: String.to_integer(System.get_env("POSTGRES_PORT", "5433")),
  database: "sernac_reclamos_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :sernac_jido, SernacWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "CE2tjlyWkZqtUv5pptYz6APYhKUVvNQKfl7Ab130sYoaQVKVJDimXp1KrgVBzaLM",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true
