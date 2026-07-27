defmodule Sernac.Reclamos do
  @moduledoc false
  use Ash.Domain, otp_app: :sernac_jido

  resources do
    resource(Sernac.Reclamos.Reclamo)
  end
end
