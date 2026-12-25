# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # \footnote{…} — inline in the source, lifted to CoreModel::Footnote.
      class Footnote < InlineContainer; end
    end
  end
end
