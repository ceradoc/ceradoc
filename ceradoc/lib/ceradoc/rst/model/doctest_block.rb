# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A doctest block: an interactive Python session starting with `>>>`.
      class DoctestBlock < Base
        attribute :content, :string

        key_value do
          map 'content', to: :content
        end
      end
    end
  end
end
