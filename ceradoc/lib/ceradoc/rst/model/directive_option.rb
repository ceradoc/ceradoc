# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # One directive option (`:name: value`), typed key-value.
      class DirectiveOption < Base
        attribute :name, :string
        attribute :value, :string

        key_value do
          map 'name', to: :name
          map 'value', to: :value
        end
      end
    end
  end
end
