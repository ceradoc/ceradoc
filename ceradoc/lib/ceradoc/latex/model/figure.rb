# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `figure` / `figure*` float: body blocks plus the float's own
      # `\caption` and `\label`.
      class Figure < BlockContainer
        attribute :caption, Caption
        attribute :label, :string
      end
    end
  end
end
