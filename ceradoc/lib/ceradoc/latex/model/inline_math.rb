# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # Inline math: `$…$` and `\(…\)`.
      class InlineMath < Inline
        attribute :content, :string
      end
    end
  end
end
