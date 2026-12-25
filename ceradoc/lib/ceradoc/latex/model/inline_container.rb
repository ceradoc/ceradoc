# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # An inline that wraps nested inline content (`\textbf{…}`,
      # `\href{url}{label}`, `\footnote{…}`). `children` is heterogeneous,
      # so it carries the polymorphic-class marker.
      class InlineContainer < Inline
        attribute :children, Inline, collection: true, polymorphic_class: true, default: -> { [] }
      end
    end
  end
end
