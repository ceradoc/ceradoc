# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A block carried verbatim: reStructuredText source that CoreModel has
      # no node for (an external target, a substitution definition) keeps its
      # exact spelling through {CoreModel::PassBlock} instead of being
      # dropped. Never produced by the parser.
      class RawBlock < Base
        attribute :content, :string

        key_value do
          map 'content', to: :content
        end
      end
    end
  end
end
