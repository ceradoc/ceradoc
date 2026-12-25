# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # Raw passthrough block — LaTeX source carried verbatim, the twin of
      # CoreModel::PassBlock.
      class RawBlock < Block
        attribute :content, :string
      end
    end
  end
end
