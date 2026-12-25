# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # Plain text run.
      class Text < Inline
        attribute :content, :string
      end
    end
  end
end
