# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      # Shared behaviour of the per-element serializers: nested dispatch,
      # inline emission and body indentation.
      class Base
        INDENT = '   '

        # @param node [Ceradoc::Rst::Model::Base]
        # @return [String] this node's reStructuredText source
        def serialize(node)
          raise NotImplementedError, "#{self.class} must implement #serialize"
        end

        private

        # Blocks are separated by one blank line.
        def emit_blocks(blocks)
          Array(blocks).filter_map { |block| dispatch(block) }.join("\n\n")
        end

        def dispatch(node)
          Serializers.serializer_for(node).serialize(node)
        end

        def emit_inlines(nodes)
          Array(nodes).map { |node| dispatch(node) }.join
        end

        # Indents a nested body by one level, leaving blank lines empty.
        def indent(text)
          text.split("\n").map { |line| line.strip.empty? ? '' : "#{INDENT}#{line}" }.join("\n")
        end

        def blank_line_prefix
          "\n\n"
        end
      end
    end
  end
end
