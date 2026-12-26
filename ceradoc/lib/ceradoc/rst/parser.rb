# frozen_string_literal: true

require 'parsanol/parg'

module Ceradoc
  module Rst
    # Text -> the typed {Rst::Model} tree.
    #
    # Block structure comes from the sealed PARG artifact
    # (grammar/ceradoc-rst.parg); this class hydrates the typed model from
    # that tree. Indentation-relative bodies (block quotes, definition
    # bodies, directive/literal content, list-item content) are captured as
    # raw lines by the grammar and re-parsed on their de-indented text, so
    # nesting is recursive rather than enumerated in the grammar.
    #
    # This class never emits a target format: conversion to any other format
    # goes through CoreModel (see {Rst::Transform}).
    class Parser
      GRAMMAR_DIR = File.expand_path('../../../grammar', __dir__).freeze
      SOURCE_PATH = File.join(GRAMMAR_DIR, 'ceradoc-rst.parg').freeze
      ARTIFACT_PATH = File.join(GRAMMAR_DIR, 'ceradoc-rst.artifact.json').freeze

      # Directives whose body is verbatim source code.
      CODE_DIRECTIVES = %w[code code-block sourcecode highlight].freeze

      def parse(source)
        @adornment_levels = {}
        blocks = build_blocks(document_tree(source))
        document = Model::Document.new(blocks: blocks)
        promote_document_title(document)
        normalize_section_levels(document.blocks)
        document
      end

      # Inline-only entry point (one paragraph's worth of text).
      def parse_inline(text)
        return [] if text.nil? || text.empty?

        build_inlines(artifact.parse('inline', fold_lines(text)))
      end

      private

      def artifact
        # Parsed grammar state is per Ractor: the artifact carries mutable
        # caches that cannot cross a Ractor boundary.
        RactorSupport.fetch(:rst_grammar_artifact) do
          Parsanol::PARG::Artifact.load(ARTIFACT_PATH)
        end
      end

      # The document rule is a star repetition of blocks, wrapped in one
      # named capture so the sealed artifact's `model_bindings` table has a
      # node to hang the Document on. When it matches nothing (empty input,
      # blank lines only) the engine yields the zero-length slice instead of
      # an empty node list.
      def document_tree(source)
        tree = artifact.parse('document', source.to_s)
        blocks = tree.is_a?(Hash) ? tree[:document] : tree
        blocks.is_a?(Array) ? blocks : []
      end

      # ---- grammar-tree accessors ----

      def text_of(value)
        case value
        when Array then value.map { |item| text_of(item) }.join
        when Hash then value.values.map { |item| text_of(item) }.join
        else value.to_s
        end
      end

      # Flattens a captured line array into plain lines. Blank lines are
      # kept: they are significant inside literal and directive bodies.
      def lines_of(value)
        case value
        when Array then value.flat_map { |item| lines_of(item) }
        when Hash
          return [text_of(value[:ln])] if value.key?(:ln)

          value.values.flat_map { |item| lines_of(item) }
        else
          [text_of(value)]
        end
      end

      def node_kind(node)
        node.is_a?(Hash) ? node.keys.first : nil
      end

      # A named rule under a repetition yields one Hash per match wrapping
      # that rule's captures: unwrap so callers see the item payload.
      # One match of a named rule is a bare Hash; several are an Array.
      # `Array(hash)` would explode it into pairs, so wrap explicitly.
      def list_of(value)
        value.is_a?(Hash) ? [value] : Array(value)
      end

      def unwrap(nodes, key)
        list_of(nodes).map { |node| node.is_a?(Hash) && node.key?(key) ? node[key] : node }
      end

      # ---- section levels ----

      # reStructuredText assigns hierarchy by order of first use of an
      # adornment style, not by the adornment character itself.
      def level_for(overline, underline)
        key = "#{overline || ''}\b#{underline}"
        @adornment_levels[key] ||= @adornment_levels.length + 1
      end

      # docutils' "document title" transform: a document whose only
      # top-level section is also its first block promotes that section's
      # title to the document title.
      def promote_document_title(document)
        blocks = document.blocks
        return unless blocks.first.is_a?(Model::Section)

        top = blocks.first.level
        return if blocks.drop(1).any? { |b| b.is_a?(Model::Section) && b.level == top }

        section = blocks.shift
        document.title = Model::Title.new(
          text: section.title,
          children: section.children,
          adornment: section.adornment
        )
        blocks.unshift(*section.blocks)
      end

      # docutils numbers hierarchy by order of first adornment use, and a
      # promoted document title consumes the first position. Renumbering
      # afterwards makes the outermost section level 1 — the level the other
      # spokes use for their outermost section, so the hub sees one
      # convention from every format.
      def normalize_section_levels(blocks, mapping = {})
        Array(blocks).each do |block|
          next unless block.is_a?(Model::Section)

          mapping[block.level] ||= mapping.length + 1
          block.level = mapping[block.level]
          normalize_section_levels(block.blocks, mapping)
        end
      end

      # ---- blocks ----

      def build_blocks(nodes)
        Array(nodes).each_with_object([]) do |node, blocks|
          built = build_block(node)
          blocks.concat(Array(built)) if built
        end
      end

      def build_block(node)
        kind = node_kind(node)
        payload = node[kind]
        case kind
        when :section then build_section(payload)
        when :transition then Model::Transition.new(adornment: text_of(payload)[0])
        when :paragraph then build_paragraph(payload)
        when :bullet_list then build_bullet_list(payload)
        when :enumerated_list then build_enumerated_list(payload)
        when :definition_list then build_definition_list(payload)
        when :field_list then build_field_list(payload)
        when :block_quote then Model::BlockQuote.new(blocks: parse_body(payload))
        when :line_block then build_line_block(payload)
        when :literal_block then Model::LiteralBlock.new(content: body_text(payload[:content]))
        when :doctest_block then Model::DoctestBlock.new(content: lines_of(payload).join("\n").strip)
        when :directive then build_directive(payload)
        when :footnote then build_labeled(Model::Footnote, payload)
        when :citation then build_labeled(Model::Citation, payload)
        when :substitution then build_substitution(payload)
        when :target then build_target(payload)
        when :comment then build_comment(payload)
        when :grid_table then TableBuilder.new(:grid, lines_of(payload), self).build
        when :simple_table then TableBuilder.new(:simple, lines_of(payload), self).build
        end
      end

      def build_section(payload)
        overline = present(text_of(payload[:overline]))
        underline = text_of(payload[:underline])[0]
        title = text_of(payload[:title]).strip
        Model::Section.new(
          level: level_for(overline && overline[0], underline),
          title: title,
          children: parse_inline(title),
          adornment: underline,
          overline: !overline.nil?
        )
      end

      def build_paragraph(payload)
        text = lines_of(payload).join("\n").strip
        Model::Paragraph.new(text: text, children: parse_inline(text))
      end

      # ---- lists ----

      def build_bullet_list(payload)
        Model::BulletList.new(items: items_of(payload).map { |item| build_list_item(item) })
      end

      def build_enumerated_list(payload)
        items = items_of(payload).map { |item| build_list_item(item) }
        split_enumerator_families(items).map do |group|
          Model::EnumeratedList.new(enumerator: group.first&.marker, items: group)
        end
      end

      # The grammar gathers every blank-line-separated enumerated item
      # into one list; docutils starts a new list whenever the enumerator
      # family changes (`#.` auto vs `1.` arabic vs `a.` alpha, and the
      # `.` vs `)` suffix), so the merged run splits back apart here.
      def split_enumerator_families(items)
        items.chunk_while do |left, right|
          enumerator_family(left.marker) == enumerator_family(right.marker)
        end.to_a
      end

      def enumerator_family(marker)
        text = marker.to_s
        body = text[/\A[^.)]*/].to_s
        suffix = text.end_with?(')') ? ')' : '.'
        kind =
          case body
          when /\A#+\z/ then :auto
          when /\A\d+\z/ then :arabic
          when /\A[a-z]+\z/ then :lower_alpha
          when /\A[A-Z]+\z/ then :upper_alpha
          else :other
          end
        [kind, suffix]
      end

      def items_of(payload)
        unwrap(payload.is_a?(Hash) ? payload[:item] : payload, :item)
      end

      def build_list_item(payload)
        text = text_of(payload[:text]).strip
        Model::ListItem.new(
          marker: present(text_of(payload[:marker])),
          text: text,
          children: parse_inline(text),
          blocks: parse_body(payload[:body])
        )
      end

      def build_definition_list(payload)
        Model::DefinitionList.new(
          items: unwrap(payload, :definition_item).map do |item|
            term = text_of(item[:term]).strip
            Model::DefinitionTerm.new(
              text: term,
              children: parse_inline(term),
              definitions: [Model::Definition.new(blocks: parse_body(item[:definition]))]
            )
          end
        )
      end

      def build_field_list(payload)
        Model::FieldList.new(
          fields: unwrap(payload, :field).map do |field|
            value = text_of(field[:text]).strip
            Model::Field.new(
              name: text_of(field[:name]).strip,
              value: value,
              children: parse_inline(value),
              blocks: parse_body(field[:body])
            )
          end
        )
      end

      def build_line_block(payload)
        Model::LineBlock.new(
          lines: list_of(payload).filter_map do |line|
            next unless line.is_a?(Hash) && line.key?(:text)

            text = text_of(line[:text])
            Model::LineBlockLine.new(
              indent: text_of(line[:indent]).length,
              text: text,
              children: parse_inline(text)
            )
          end
        )
      end

      # ---- explicit markup ----

      def build_directive(payload)
        name = text_of(payload[:name])
        argument = present(text_of(payload[:argument]))
        content = body_text(payload[:body])
        return build_code_directive(name, argument, content) if CODE_DIRECTIVES.include?(name)

        Model::Directive.new(
          name: name,
          argument: argument,
          options: list_of(payload[:options]).map do |option|
            pair = option.is_a?(Hash) ? option[:option] : option
            Model::DirectiveOption.new(
              name: text_of(pair[:name]),
              value: present(text_of(pair[:value]))
            )
          end,
          content: content,
          blocks: parse_body(payload[:body])
        )
      end

      def build_code_directive(name, argument, content)
        Model::LiteralBlock.new(
          content: content,
          language: argument,
          directive: name
        )
      end

      def build_labeled(klass, payload)
        text = present(text_of(payload[:text]))
        klass.new(
          label: text_of(payload[:label]),
          content: text || body_text(payload[:body]),
          children: text ? parse_inline(text) : [],
          blocks: parse_body(payload[:body])
        )
      end

      def build_substitution(payload)
        argument = present(text_of(payload[:argument]))
        Model::SubstitutionDefinition.new(
          name: text_of(payload[:name]),
          directive: text_of(payload[:directive]),
          argument: argument,
          children: argument ? parse_inline(argument) : []
        )
      end

      def build_target(payload)
        Model::Target.new(
          name: present(text_of(payload[:name]).delete('`')),
          uri: present(text_of(payload[:uri]))
        )
      end

      def build_comment(payload)
        Model::Comment.new(
          text: present(text_of(payload[:text])),
          blocks: parse_body(payload[:body])
        )
      end

      # ---- nested bodies ----

      def body_text(value)
        deindent(trim_trailing_blanks(lines_of(value))).join("\n")
      end

      def parse_body(value)
        text = body_text(value)
        return [] if text.strip.empty?

        build_blocks(document_tree(text))
      end

      def trim_trailing_blanks(lines)
        last = lines.rindex { |line| !line.strip.empty? }
        last.nil? ? lines : lines[0..last]
      end

      def deindent(lines)
        indents = lines.reject { |line| line.strip.empty? }.map { |line| line[/\A */].length }
        min = indents.min || 0
        return lines if min.zero?

        lines.map { |line| line.length <= min ? '' : line[min..] }
      end

      # ---- inline ----

      # reStructuredText has no inline hard break: a paragraph's line
      # endings fold to spaces before the inline entry runs.
      def fold_lines(text)
        text.gsub("\r\n", ' ').tr("\n", ' ')
      end

      def build_inlines(nodes)
        Array(nodes).each_with_object([]) do |node, inlines|
          inline = build_inline(node)
          next unless inline

          merge_inline(inlines, inline)
        end
      end

      # Adjacent text runs merge: the grammar restarts a text capture at
      # every potential markup character.
      def merge_inline(inlines, inline)
        last = inlines.last
        if last.is_a?(Model::Text) && inline.is_a?(Model::Text)
          last.text = "#{last.text}#{inline.text}"
        else
          inlines << inline
        end
      end

      def build_inline(node)
        return Model::Text.new(text: text_of(node)) unless node.is_a?(Hash)

        kind = node_kind(node)
        payload = node[kind]
        case kind
        when :text then Model::Text.new(text: text_of(payload))
        when :escaped then Model::Text.new(text: text_of(payload)[1..])
        when :emphasis then Model::Emphasis.new(children: build_inlines(payload))
        when :strong then Model::Strong.new(children: build_inlines(payload))
        when :literal then Model::Literal.new(text: text_of(payload[:text]))
        when :interpreted
          text = text_of(payload[:text])
          Model::InterpretedText.new(
            role: present(text_of(payload[:role])),
            text: text,
            children: parse_inline(text)
          )
        when :reference then build_reference(payload, anonymous: false)
        when :anonymous_reference then build_reference(payload, anonymous: true)
        when :footnote_reference then Model::FootnoteReference.new(label: text_of(payload[:label]))
        when :citation_reference then Model::CitationReference.new(label: text_of(payload[:label]))
        when :substitution_reference then Model::SubstitutionReference.new(name: text_of(payload[:name]))
        when :inline_target then Model::InlineTarget.new(name: text_of(payload[:name]))
        else Model::Text.new(text: text_of(node))
        end
      end

      def build_reference(payload, anonymous:)
        text = text_of(payload[:text])
        Model::Reference.new(
          text: text,
          target: present(text_of(payload[:target])),
          anonymous: anonymous,
          children: parse_inline(text)
        )
      end

      def present(value)
        value.nil? || value.empty? ? nil : value
      end
    end
  end
end
