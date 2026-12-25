# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `rule toc { … }` — a derivation. The rule matches over the document
      # and produces blocks which are spliced into the document as if
      # authored. `expressions` holds the parsed body (source order);
      # `source` keeps the body text for a body that did not parse. `depth`
      # is the rule's own recursion bound (`rule expand depth: 2 { … }`), or
      # nil when the rule leaves the bound to the evaluation options.
      class RuleDeclaration < Base
        attribute :name, :string
        attribute :depth, :integer
        attribute :expressions, Expression, collection: true, polymorphic_class: true
        attribute :source, :string
      end
    end
  end
end
