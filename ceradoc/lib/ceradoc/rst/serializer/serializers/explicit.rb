# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Footnote and citation definitions: `.. [label] body`.
        class Footnote < Base
          def serialize(node)
            labeled_block(node)
          end

          private

          def labeled_block(node)
            lines = [".. [#{node.label}] #{node.content}".strip]
            body = emit_blocks(node.blocks)
            lines.push('', indent(body)) unless body.empty?
            lines.join("\n")
          end
        end

        class Citation < Footnote
        end

        # Substitution definition: `.. |name| directive:: argument`.
        class SubstitutionDefinition < Base
          def serialize(node)
            head = ".. |#{node.name}| #{node.directive}::"
            head = "#{head} #{node.argument}" if node.argument.to_s.length.positive?
            head
          end
        end

        # Target: `.. _name: uri`, or `.. _name:` for an internal anchor.
        class Target < Base
          def serialize(node)
            node.uri.to_s.empty? ? ".. _#{node.name}:" : ".. _#{node.name}: #{node.uri}"
          end
        end
      end
    end
  end
end
