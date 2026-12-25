# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # One definition body: a nested block sequence.
      class Definition < Base
        attribute :blocks, Base, collection: true, default: []

        key_value do
          map 'blocks', to: :blocks, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
