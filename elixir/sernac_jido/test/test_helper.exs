# Los tests :browser levantan Chromium (Playwright) y son lentos; se excluyen por
# defecto y se corren con `mix test --include browser`.
ExUnit.start(exclude: [:browser])
Ecto.Adapters.SQL.Sandbox.mode(Sernac.Repo, :manual)
