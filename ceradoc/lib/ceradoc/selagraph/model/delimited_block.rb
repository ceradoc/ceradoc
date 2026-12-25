# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # A verbatim delimited block — `--`, `++++`, `_____`. The delimiter run
      # is captured so a `++++` stem block and a `_____` quote block stay
      # distinguishable; the body is line-verbatim.
      class DelimitedBlock < Base
        attribute :delimiter, :string
        attribute :lines, :string, collection: true
        # A bare `~~~~` block carries markup, so its body is parsed as
        # blocks; the `--` / `++++` / `_____` bodies are line-verbatim.
        attribute :blocks, Base, collection: true, polymorphic_class: true

        def text
          Array(lines).join("\n")
        end
      end
    end
  end
end
