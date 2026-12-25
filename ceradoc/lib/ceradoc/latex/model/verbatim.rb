# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `verbatim` / `lstlisting` body: emitted exactly as written, never
      # interpreted.
      class Verbatim < Block
        attribute :content, :string
        attribute :language, :string
      end
    end
  end
end
