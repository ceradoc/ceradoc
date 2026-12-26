# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `\multicolumn{span}{column spec}{content}`: a tabular cell that
      # spans several columns and carries its own column specification.
      class Multicolumn < InlineContainer
        attribute :colspan, :integer
        attribute :column_spec, :string
      end
    end
  end
end
