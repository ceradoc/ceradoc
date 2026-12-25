# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A substitution reference: `|name|`.
      class SubstitutionReference < Base
        attribute :name, :string

        key_value do
          map 'name', to: :name
        end
      end
    end
  end
end
