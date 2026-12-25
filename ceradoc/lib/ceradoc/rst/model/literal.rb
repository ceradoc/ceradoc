# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # Inline literal: `` ``text`` ``.
      class Literal < Base
        attribute :text, :string

        key_value do
          map 'text', to: :text
        end
      end
    end
  end
end
