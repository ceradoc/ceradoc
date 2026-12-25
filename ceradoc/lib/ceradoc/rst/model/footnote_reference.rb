# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A footnote reference: `[1]_`, `[#note]_` or `[*]_`.
      class FootnoteReference < Base
        attribute :label, :string

        key_value do
          map 'label', to: :label
        end
      end
    end
  end
end
