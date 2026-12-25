# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # The root of a Selagraph document: the interpreter line, then a flat
      # sequence of top-level constructs. Sections nest their own children,
      # so the tree is two levels deep at the root by design.
      class Document < Base
        attribute :shebang, Shebang
        attribute :blocks, Base, collection: true, polymorphic_class: true

        # The `mode: …` directive in document order. A directive written
        # under a document title (`= Title`) sits in the title section's
        # blocks, so the search descends through sections.
        def mode_directive
          find_mode(Array(blocks))
        end

        # `interpretive` when the document declares it, `markup` otherwise.
        # `markup` is the default, so a document without a directive never
        # evaluates anything.
        def mode
          mode_directive&.mode || 'markup'
        end

        def interpretive?
          mode == 'interpretive'
        end

        private

        def find_mode(nodes)
          Array(nodes).each do |node|
            return node if node.is_a?(ModeDirective)

            next unless node.is_a?(Section)

            found = find_mode(Array(node.blocks))
            return found if found
          end
          nil
        end
      end
    end
  end
end
