# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # A command Ceradoc does not interpret, carried verbatim so nothing
      # the author wrote is dropped. The twin of CoreModel::RawInlineElement.
      class RawInline < Inline
        attribute :content, :string
      end
    end
  end
end
