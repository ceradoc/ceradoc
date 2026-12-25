# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A citation reference: `[CIT2001]_`.
      class CitationReference < Base
        attribute :label, :string

        key_value do
          map 'label', to: :label
        end
      end
    end
  end
end
