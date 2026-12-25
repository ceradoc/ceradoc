# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `fn boilerplate(only: below|above) -> block` — a declared function
      # signature: name, typed parameters and the result type.
      class FunctionDeclaration < Base
        attribute :name, :string
        attribute :params, FunctionParameter, collection: true
        attribute :result, :string
      end
    end
  end
end
