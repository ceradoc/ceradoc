# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # \url{…} (no label) and \href{url}{label} (labelled).
      class Link < InlineContainer
        attribute :target, :string
      end
    end
  end
end
