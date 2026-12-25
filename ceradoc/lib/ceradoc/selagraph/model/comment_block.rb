# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `////` … `////` — a delimited comment block.
      class CommentBlock < Base
        attribute :lines, :string, collection: true

        def text
          Array(lines).join("\n")
        end
      end
    end
  end
end
