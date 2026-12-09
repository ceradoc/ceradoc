# frozen_string_literal: true

module Ceradoc
  module CoreModel
    # Language selector (i18n M1a, #391): filter/extract a document tree
    # by language.
    #
    # A section's effective language is its own `lang`, falling back to
    # the nearest tagged ancestor's; untagged sections outside any
    # tagged ancestor are the document's base tree. `select` returns a
    # deep copy of the tree in which only sections whose effective
    # language matches survive — the aligned-mode "pick one language's
    # tree" operation behind metanorma/coradoc#127.
    module LanguageSelector
      module_function

      # @param tree [StructuralElement] a document or section tree
      # @param lang [String, nil] canonical language code; nil selects
      #   the base (untagged) tree
      # @return [StructuralElement] a copy of the tree with only the
      #   matching language subtrees
      def select(tree, lang)
        raise ArgumentError, "expected a StructuralElement tree, got #{tree.class}" unless tree.is_a?(StructuralElement)

        copy = tree.class.from_hash(tree.to_hash)
        keep_subtrees!(copy, lang, nil)
        copy
      end

      def matches?(effective_lang, requested)
        effective_lang == requested
      end

      def keep_subtrees!(node, requested, inherited)
        node.children = Array(node.children).filter_map do |child|
          next child unless child.is_a?(StructuralElement)

          effective = child.lang || inherited
          next nil unless matches?(effective, requested)

          keep_subtrees!(child, requested, effective)
          child
        end
      end
    end
  end
end
