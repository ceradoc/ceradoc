# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # A known block-bearing environment whose nesting is meaningful but
      # whose alignment is not modelled (`center`, `flushleft`,
      # `flushright`): the body is kept as blocks.
      class Environment < BlockContainer
        attribute :name, :string
      end
    end
  end
end
