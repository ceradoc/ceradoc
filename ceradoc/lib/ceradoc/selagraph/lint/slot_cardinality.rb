# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Lint
      # SEL002 — a typed block's slots must match its type's cardinality:
      # every `requires:` slot is filled, and every filled slot is one the
      # type `allows:`. Severity: error (a missing required slot leaves the
      # block without a value its consumers read; a slot the type does not
      # allow is ignored by every consumer, so the author's data is silently
      # dropped).
      #
      # A type's slots along its inheritance chain are the vocabulary's own
      # ({Ceradoc::Selagraph::Vocabulary::TypeEntry#allowed_slots}); a block
      # whose type the document does not declare is SEL001's finding, not
      # this rule's.
      class SlotCardinality < Ceradoc::Lint::Rule
        rule_id 'SEL002'
        applies_to :selagraph

        SEVERITY = 'error'

        TITLE_SLOT = 'title'

        def check(document, path)
          vocabulary = vocabulary_of(document)

          typed_nodes(document).flat_map do |type, node|
            violations(type, node, vocabulary, path)
          end
        end

        private

        def violations(type, node, vocabulary, path)
          entry = vocabulary.type(type)
          return [] if entry.nil?

          filled = filled_slots(node)
          permitted = (entry.allowed_slots(vocabulary) + Array(entry.requires)).uniq

          missing = Array(entry.requires).reject { |slot| filled.include?(slot.to_s) }
          extra = filled - permitted.map(&:to_s)

          missing.map do |slot|
            build_diagnostic(path: path, severity: SEVERITY,
                             message: "type #{type} requires the #{slot} slot, which is not filled")
          end + extra.map do |slot|
            build_diagnostic(path: path, severity: SEVERITY,
                             message: "the #{slot} slot is not allowed by type #{type}")
          end
        end

        # The slots a node fills: its field lines, plus the title it carries
        # as a model attribute when the type requires one.
        def filled_slots(node)
          names = Array(node.fields).map { |field| field.name.to_s }
          names << TITLE_SLOT if node.class.attributes.key?(:title) && !node.title.to_s.strip.empty?
          names.uniq
        end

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

        def nodes(document)
          Ceradoc::Lint::Walker.nodes(document)
        end
      end
    end
  end
end
