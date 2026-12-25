# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # An explicit target: `.. _name: uri` (external) or `.. _name:`
      # (internal, anchors the following block). `raw` keeps the source
      # spelling for verbatim round-trips.
      class Target < Base
        attribute :name, :string
        attribute :uri, :string
        attribute :raw, :string

        key_value do
          map 'name', to: :name
          map 'uri', to: :uri
          map 'raw', to: :raw
        end
      end
    end
  end
end
