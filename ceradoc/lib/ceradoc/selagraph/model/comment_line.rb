# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `// a comment` — a single-line comment.
      class CommentLine < Base
        attribute :text, :string
      end
    end
  end
end
