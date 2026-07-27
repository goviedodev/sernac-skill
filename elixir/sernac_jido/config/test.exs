import Config

# No pegarle a la red ni requerir ANTHROPIC_API_KEY al correr mix test.
config :sernac_jido, :llm_client, Sernac.LLM.MockClient

# Configure your database for test.
#
# Same "sernac-skill" Docker container as dev, distinct database so tests
# never touch dev data. MIX_TEST_PARTITION lets you run tests concurrently.
config :sernac_jido, Sernac.Repo,
  username: System.get_env("POSTGRES_USER", "sernac"),
  password: System.get_env("POSTGRES_PASSWORD", "sernac_dev_2026"),
  hostname: System.get_env("POSTGRES_HOST", "localhost"),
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
