defmodule Sernac.DataCase do
  @moduledoc """
  Test case for tests that need access to `Sernac.Repo`.

  Wraps each test in an SQL sandbox transaction so changes are rolled back
  automatically; use `async: true` for tests that don't share connections.
  """

  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox
  alias ExUnit.Callbacks

  using do
    quote do
      alias Sernac.Repo
    end
  end

  setup tags do
    Sernac.DataCase.setup_sandbox(tags)
    :ok
  end

  def setup_sandbox(tags) do
    pid = Sandbox.start_owner!(Sernac.Repo, shared: not tags[:async])
    Callbacks.on_exit(fn -> Sandbox.stop_owner(pid) end)
  end
end
