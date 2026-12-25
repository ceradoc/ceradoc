# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A literal block: text shown verbatim (a `::` block, or a
      # `.. parsed-literal::` / `.. code::` directive body).
      class LiteralBlock < Base
        attribute :content, :string
        # Language of a `.. code:: <lang>` directive body; nil for a
        # plain `::` literal block.
        attribute :language, :string
        # The directive name the source used, when it was a directive.
        attribute :directive, :string

        key_value do
          map 'content', to: :content
          map 'language', to: :language
          map 'directive', to: :directive
        end
      end
    end
  end
end
