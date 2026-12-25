# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `mode: interpretive` — the document declares whether it computes.
      # Absent, the document is `markup` and every interpretive construct is
      # literal text that round-trips unchanged.
      class ModeDirective < Base
        attribute :mode, :string
      end
    end
  end
end
