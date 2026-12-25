# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # An inline internal target: `` _`name` ``.
      class InlineTarget < Base
        attribute :name, :string

        key_value do
          map 'name', to: :name
        end
      end
    end
  end
end
