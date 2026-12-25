# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # Reads and writes a Selagraph declaration list — the `key: value`
    # declarations inside a `[...]` block attribute line.
    #
    # A declaration list is a spelling, not a parser branch: the block
    # attribute line stays verbatim in the model's `block_attributes`, and
    # this class is the one place that knows how to read the declarations
    # out of it and how to write them back. The tree builder uses it to
    # carry `type:`, `lang:`, `script:` and `tag:` as typed data; the
    # serializer uses it to render a declaration list for a node that was
    # rebuilt from CoreModel and therefore has no verbatim line.
    class DeclarationList
      # The declarations the specification names: `type:` types the block,
      # `lang:`/`script:` state its localization, `tag:` aligns a variant
      # with the construct it restates. Any other `key: value` item of a
      # declaration list is an undeclared declaration and is carried the
      # same way.
      KEYS = %w[type lang script tag].freeze

      # `name` or a dotted `module.name`, exactly the names the grammar's
      # `dotted_name` accepts.
      NAME = /[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*/
      DECLARATION = /\A\s*(#{NAME})\s*:\s*(.*)\z/m

      class << self
        # True for a declaration key the specification names. The hub
        # carries declarations and a typed block's field lines as element
        # attributes of the same node; this is how the way back tells one
        # from the other.
        def declaration_key?(name)
          KEYS.include?(name.to_s)
        end

        # The declarations of a block attribute line, in source order, as
        # `[key, value]` pairs.
        def declarations(text)
          items(text).filter_map { |item| declaration(item) }
        end

        # True when the block attribute line carries at least one
        # declaration. An AsciiDoc-inherited attribute line (`[source,ruby]`,
        # `[cols="<,^"]`) carries none.
        def declaration?(text)
          !declarations(text).empty?
        end

        # The items of a block attribute line that are not declarations —
        # the AsciiDoc-inherited styling channel (`source`, `ruby`,
        # `cols="<,^"`), one item per comma-separated entry.
        def attributes(text)
          items(text).reject { |item| declaration(item) }
        end

        # The canonical spelling of a declaration list. +declarations+ are
        # {Model::Attribute} nodes, so the model stays the single source of
        # truth for the values.
        def render(declarations)
          Array(declarations).map { |declaration| render_entry(declaration.key, declaration.value) }.join(', ')
        end

        private

        # Split a bracket attribute line on the commas that separate its
        # items. A comma inside a quoted AsciiDoc value (`cols="<,^,^"`)
        # belongs to the value, not to the item list.
        def items(text)
          source = text.to_s
          return [] if source.strip.empty?

          items = []
          current = +''
          quote = nil
          source.each_char do |character|
            if quote
              current << character
              quote = nil if character == quote
            elsif ['"', "'"].include?(character)
              quote = character
              current << character
            elsif character == ','
              items << current.strip
              current = +''
            else
              current << character
            end
          end
          items << current.strip
          items.reject(&:empty?)
        end

        def declaration(item)
          match = DECLARATION.match(item)
          return nil unless match

          [match[1], match[2].strip]
        end

        def render_entry(key, value)
          value.nil? || value.to_s.empty? ? "#{key}:" : "#{key}: #{value}"
        end
      end
    end
  end
end
