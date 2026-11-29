# frozen_string_literal: true

module Ceradoc
  module Roundtrip
    # Reduces a CoreModel tree to plain Ruby data so two trees can be
    # compared structurally and the first difference located by path.
    #
    # Positional bookkeeping (`source_line`) is not part of document
    # meaning and is dropped; everything else participates.
    #
    # Partition boundaries between adjacent text nodes carry no meaning
    # either: serialize+re-parse legitimately re-splits a run of text
    # (soft breaks, entity boundaries), so adjacent TextContent siblings
    # are merged by concatenation before comparison.
    module Projection
      IGNORED_ATTRIBUTES = %i[source_line].freeze
      TEXTUAL_TYPE = 'TextContent'
      # Inline containers keep the raw source run in `content` alongside
      # the structured `children`; the raw echo never survives canonical
      # re-emission (marker style, entity forms), so when children are
      # present they are authoritative and the echo is not compared.
      ECHO_UNDER_CHILDREN = %w[ParagraphBlock ListItem].freeze

      module_function

      # @param node [Object] a CoreModel node, collection or scalar
      # @return [Object] hashes, arrays and scalars only
      def of(node, ignored: IGNORED_ATTRIBUTES)
        case node
        when Lutaml::Model::Serializable then model(node, ignored)
        when Array then merge_partitions(node.map { |child| of(child, ignored: ignored) })
        else node
        end
      end

      # @return [Array(String, Object, Object), nil] path and the two values
      #   at the first difference, or nil when equal
      def first_difference(left, right, path = '$')
        return nil if left == right

        if left.is_a?(Hash) && right.is_a?(Hash)
          hash_difference(left, right, path)
        elsif left.is_a?(Array) && right.is_a?(Array)
          array_difference(left, right, path)
        else
          [path, left, right]
        end
      end

      def model(node, ignored)
        attrs = node.class.attributes.keys - ignored
        hash = attrs.each_with_object({ '@type' => node.class.name.split('::').last }) do |name, acc|
          value = of(node.public_send(name), ignored: ignored)
          acc[name.to_s] = value unless value.nil? || value == []
        end
        hash.delete('content') if ECHO_UNDER_CHILDREN.include?(hash['@type']) && hash.key?('children')
        hash
      end

      def merge_partitions(list)
        list.each_with_object([]) do |entry, merged|
          last = merged.last
          if mergeable?(last, entry)
            merged[-1] = last.merge('text' => last['text'] + entry['text'])
          else
            merged << entry
          end
        end
      end

      def mergeable?(left, right)
        left.is_a?(Hash) && right.is_a?(Hash) &&
          left['@type'] == TEXTUAL_TYPE && right['@type'] == TEXTUAL_TYPE &&
          (left.keys - ['text']) == (right.keys - ['text']) &&
          (left.keys - ['text']).all? { |key| left[key] == right[key] }
      end

      def hash_difference(left, right, path)
        (left.keys | right.keys).each do |key|
          found = first_difference(left[key], right[key], "#{path}.#{key}")
          return found if found
        end
        nil
      end

      def array_difference(left, right, path)
        [left.size, right.size].max.times do |i|
          found = first_difference(left[i], right[i], "#{path}[#{i}]")
          return found if found
        end
        nil
      end
    end
  end
end
