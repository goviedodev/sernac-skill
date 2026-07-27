defmodule Sernac.Reclamos.Reclamo do
  @moduledoc """
  Único dato persistido del flujo de reclamos SERNAC: el folio/ticket que
  SERNAC entrega al confirmar el envío. RUT, clave y borrador del reclamo
  viven solo en el estado transitorio del Agent y nunca tocan esta tabla.
  """
  use Ash.Resource,
    otp_app: :sernac_jido,
    domain: Sernac.Reclamos,
    data_layer: AshPostgres.DataLayer

  postgres do
    table("reclamos")
    repo(Sernac.Repo)
  end

  attributes do
    uuid_primary_key(:id)
    attribute(:folio, :string, allow_nil?: false, public?: true)
    create_timestamp(:inserted_at)
  end

  actions do
    defaults([:read])

    create :registrar do
      accept([:folio])
    end
  end

  identities do
    identity(:unique_folio, [:folio])
  end
end
