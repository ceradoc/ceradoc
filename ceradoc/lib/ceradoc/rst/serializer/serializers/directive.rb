# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Directive: `.. name:: argument`, options, indented content.
        class Directive < Base
          def serialize(node)
            head = ".. #{node.name}::"
            head = "#{head} #{node.argument}" if node.argument.to_s.length.positive?
            lines = [head]
            Array(node.options).each { |option| lines << "   #{dispatch(option)}" }
            body = emit_blocks(node.blocks)
            lines.push('', indent(body)) unless body.empty?
            lines.join("\n")
          end
        end

        class DirectiveOption < Base
          def serialize(node)
            ":#{node.name}: #{node.value}".strip
          end
        end
      end
    end
  end
end
