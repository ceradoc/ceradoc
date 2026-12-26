# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Lint
      # SEL001 — a block's `type:` must be a type the document's vocabulary
      # declares. Severity: error (an undeclared type is a typo or a missing
      # `module` block: nothing downstream can resolve the block's semantics).
      #
      # The `document` module is implicit, and a module the document only
      # `use`s is opaque (it may be declared in another file), so neither is
      # reported — see the rule-set note in {Ceradoc::Selagraph::Lint}.
      class BlockTypes < Ceradoc::Lint::Rule
        rule_id 'SEL001'
        applies_to :selagraph

        SEVERITY = 'error'

        IMPLICIT_MODULES = %w[document].freeze

        def check(document, path)
          vocabulary = vocabulary_of(document)
          imported = imports_of(document)

          typed_nodes(document).filter_map do |type, _node|
            next if vocabulary.type?(type)

            module_name = type.split('.').first
            next if IMPLICIT_MODULES.include?(module_name)
            next if imported.include?(module_name) && !vocabulary.module?(module_name)

            build_diagnostic(path: path, severity: SEVERITY,
                             message: "type: #{type} is not declared by any module of this document")
          end
        end

        private

        # Every declared semantic type in the tree, with its node.
        def typed_nodes(document)
          nodes(document).filter_map do |node|
            type = node.semantic_type.to_s.strip
            [type, node] unless type.empty?
          end
        end

        def vocabulary_of(document)
          Ceradoc::Selagraph::Vocabulary.build(
            nodes(document).grep(Ceradoc::Selagraph::Model::ModuleDeclaration)
          )
        end

        def imports_of(document)
          nodes(document).grep(Ceradoc::Selagraph::Model::ModuleImport)
                         .map { |import| import.name.to_s }
        end

        def nodes(document)
          Ceradoc::Lint::Walker.nodes(document)
        end
      end
    end
  end
end
