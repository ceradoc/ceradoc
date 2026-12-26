# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      module Inline
        # Inline citation macro: `cite:[key]` or
        # `cite:[a,b,locator=p.~3,prefix=see,suffix=...]`.
        class Citation < Base
          attribute :keys, :string, collection: true
          attribute :locator, :string
          attribute :prefix, :string
          attribute :suffix, :string
        end
      end
    end
  end
end
