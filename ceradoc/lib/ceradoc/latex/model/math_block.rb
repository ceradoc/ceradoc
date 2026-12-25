# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # Display math: `\[…\]`, `$$…$$`, and the `equation` / `align` /
      # `displaymath` / `math` environments.
      class MathBlock < Block
        attribute :content, :string
        attribute :language, :string, default: -> { 'latex' }
      end
    end
  end
end
