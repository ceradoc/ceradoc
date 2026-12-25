# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # Read-only helpers over the Selagraph model tree, shared by the
    # evaluators: which attributes carry child blocks, and a pre-order
    # collector for a node class. Nothing here mutates the tree.
    module Tree
      # The model attributes that hold child blocks (`Section#blocks`,
      # `ReviewAnnotation#body`, `Term#body`, …).
      CONTAINER_ATTRIBUTES = %i[blocks body].freeze

      class << self
        # The container attributes of a node as [name, blocks] pairs.
        def child_containers(node)
          return [] unless node.is_a?(Model::Base)

          CONTAINER_ATTRIBUTES.filter_map do |attribute|
            next unless node.class.attributes.key?(attribute)

            [attribute, Array(node.public_send(attribute)).grep(Model::Base)]
          end
        end

        # The block children of a container node, in document order.
        def child_blocks(node)
          child_containers(node).flat_map { |_name, blocks| blocks }
        end

        # Every node of +klass+ at or below +node+, pre-order (a section
        # precedes its own subsections).
        def collect(node, klass, out = [])
          return out unless node.is_a?(Model::Base)

          out << node if node.is_a?(klass)
          child_blocks(node).each { |child| collect(child, klass, out) }
          out
        end

        # The structural address of +target+ below +root+: the index path
        # through the container attributes, or nil when it is not there.
        def locate(root, target)
          return [] if root.equal?(target)
          return nil unless root.is_a?(Model::Base)

          child_containers(root).each do |name, blocks|
            blocks.each_with_index do |child, index|
              nested = locate(child, target)
              return [name.to_s, index].concat(nested) if nested
            end
          end
          nil
        end

        # The structural address rendered as an expression-shaped path:
        # `doc.blocks[1].blocks[0]`.
        def path_of(root, target)
          segments = locate(root, target)
          return nil if segments.nil?

          segments.each_slice(2).with_object(['doc']) do |(name, index), out|
            out << "#{name}[#{index}]"
          end.join('.')
        end
      end
    end
  end
end
