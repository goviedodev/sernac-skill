defmodule Sernac.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      SernacWeb.Telemetry,
      Sernac.Repo,
      {DNSCluster, query: Application.get_env(:sernac_jido, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Sernac.PubSub},
      # Ubica la sesión de navegador de cada reclamo por el id de su agente, para que la
      # respuesta de la persona encuentre el proceso dueño del Port sin tener que pasear
      # pids por dentro de los Signals (ver Sernac.Browser.Sesion).
      {Registry, keys: :unique, name: Sernac.Browser.Registry},
      Sernac.Jido,
      # Start a worker by calling: Sernac.Worker.start_link(arg)
      # {Sernac.Worker, arg},
      # Start to serve requests, typically the last entry
      SernacWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Sernac.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    SernacWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
