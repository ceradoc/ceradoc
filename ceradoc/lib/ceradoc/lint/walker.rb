# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module Lint
    # Pre-order traversal over a lutaml model tree, shared by the format
    # rule sets (#671).
    #
    # A rule encapsulates its own traversal (the framework never switches on
    # node types), but every format model is a lutaml tree and the walk
    # itself is always the same: every declared attribute, every nested node,
    # arrays flattened. Declaring it ONCE here keeps the rules about their
    # invariant instead of about recursion, and keeps them independent of the
    # per-format container names (`blocks`, `inlines`, `body`, `children`).
    #
    #   refs = Walker.select(document, Latex::Model::CrossReference)
    #
    # The walk is cycle-safe (an identity set) and never mutates.
    module Walker
      module_function

      # Every model node at or below +root+, pre-order — a node precedes its
      # own children.
      #
      # @param root [Lutaml::Model::Serializable, Array, nil]
      # @return [Array<Lutaml::Model::Serializable>]
      def nodes(root)
        out = []
        walk(root, out, {}.compare_by_identity)
        out
      end

      # Every node at or below +root+ that is a +klass+.
      #
      # @param root [Lutaml::Model::Serializable, Array, nil]
      # @param klass [Class]
      # @return [Array>]
      def select(root, klass)
        nodes(root).grep(klass)
      end

      # Traversal is not part of the public contract.
      def walk(node, out, seen) # :nodoc:
        Array(node).each do |entry|
          next unless entry.is_a?(Lutaml::Model::Serializable)
          next if seen[entry]

          seen[entry] = true
          out << entry
          entry.class.attributes.each_key do |name|
            walk(entry.public_send(name), out, seen)
          end
        end
      end
      private_class_method :walk
    end
  end
end
