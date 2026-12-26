# frozen_string_literal: true

require 'parsanol/parg'

module Ceradoc
  module Latex
    # PARG-backed LaTeX parser.
    #
    # ceradoc-latex.parg owns LaTeX document structure — the preamble/body
    # split, sectioning, environments (lists, quotes, floats, verbatim,
    # tabular, display math), display math delimiters and the inline
    # constructs that carry an argument. This class only walks the grammar's
    # capture tree and builds the typed Latex::Model tree from it: there is
    # no token stream and no hand-written scanner here.
    #
    # A capture node is a single-key Hash (`{label => payload}`); a payload
    # is either the matched source text or a nested capture node/Array.
    class Parser
      include TableParser

      GRAMMAR_DIR = File.expand_path('../../../grammar', __dir__).freeze
      SOURCE_PATH = File.join(GRAMMAR_DIR, 'ceradoc-latex.parg').freeze
      ARTIFACT_PATH = File.join(GRAMMAR_DIR, 'ceradoc-latex.artifact.json').freeze

      # `\chapter` … `\paragraph`: sectioning command → document level.
      SECTION_LEVELS = {
        'chapter' => 0,
        'section' => 1,
        'subsection' => 2,
        'subsubsection' => 3,
        'paragraph' => 4
      }.freeze

      # Preamble declarations Ceradoc models, and the typed attribute each
      # one fills.
      METADATA_ATTRIBUTES = {
        title: :title,
        author: :author,
        date: :date,
        documentclass: :document_class
      }.freeze

      # Emphasis captures and the typed inline each one builds.
      INLINE_STYLES = {
        bold: Model::Bold,
        italic: Model::Italic,
        monospace: Model::Monospace,
        underline: Model::Underline,
        smallcaps: Model::Smallcaps,
        strikethrough: Model::Strikethrough
      }.freeze

      def parse(source)
        tree = artifact.parse('document', source.to_s)
        body = document_payload(tree)
        Model::Document.new(
          metadata: build_metadata(tree[:preamble] || body[:preamble]),
          blocks: build_blocks(body[:blocks])
        )
      end

      def artifact
        @artifact ||= Parsanol::PARG::Artifact.load(ARTIFACT_PATH)
      end

      private

      # The body lives under `document` when the source has a
      # `\begin{document}`, and under `body` when it does not — in which case
      # its leading declarations ride along inside as the preamble.
      def document_payload(tree)
        tree[:document] || tree[:body] || {}
      end

      def build_metadata(preamble)
        metadata = Model::Metadata.new
        each_capture(preamble) do |label, payload|
          attribute = METADATA_ATTRIBUTES[label]
          next unless attribute

          metadata.public_send(:"#{attribute}=", payload[:value][:argument].to_s.strip)
        end
        metadata
      end

      # ── blocks ────────────────────────────────────────────────────────

      def build_blocks(nodes)
        each_capture(nodes).filter_map { |label, payload| build_block(label, payload) }
      end

      def build_block(label, payload)
        case label
        when :section then build_section(payload)
        when :paragraph then Model::Paragraph.new(inlines: build_inlines(payload))
        when :list then build_list(payload)
        when :quote then Model::QuoteBlock.new(blocks: build_blocks(payload[:blocks]))
        when :verbatim then Model::Verbatim.new(content: environment_body(payload[:content]))
        when :display_math then Model::MathBlock.new(content: payload[:content].to_s, language: 'latex')
        when :math_environment
          Model::MathBlock.new(content: environment_body(payload[:content]), language: 'latex')
        when :figure then build_figure(payload)
        when :tabular then build_table(payload)
        when :alignment then Model::Environment.new(name: payload[:kind].to_s, blocks: build_blocks(payload[:blocks]))
        when :raw_environment then Model::RawEnvironment.new(name: payload[:env].to_s, content: payload[:content].to_s)
        when :image then Model::Image.new(src: payload[:path][:argument].to_s.strip)
        when :caption
          # A `\caption` outside a float has nothing to caption; its text is
          # kept as a paragraph rather than dropped.
          Model::Paragraph.new(inlines: build_inlines(payload[:content]))
        when :label, :raw, :text, :newline, :optional, :argument, :command, :env, :kind
          nil # carried by a parent construct, or layout noise
        else
          raise ArgumentError, "unmodelled LaTeX block capture: #{label}"
        end
      end

      def build_section(payload)
        Model::Section.new(
          level: SECTION_LEVELS[payload[:command].to_s],
          inlines: build_inlines(payload[:title][:content]),
          label: payload[:label] && payload[:label][:argument].to_s.strip
        )
      end

      def build_list(payload)
        items = each_capture(payload[:items]).filter_map do |label, item|
          next unless label == :item

          Model::ListItem.new(
            label: item[:label]&.to_s,
            blocks: strip_item_padding(build_blocks(item[:blocks]))
          )
        end
        case payload[:kind].to_s
        when 'enumerate' then Model::OrderedList.new(items: items)
        when 'description' then Model::DescriptionList.new(items: items)
        else Model::UnorderedList.new(items: items)
        end
      end

      # A float body interleaves caption/label with ordinary blocks.
      def build_figure(payload)
        figure = Model::Figure.new
        each_capture(payload[:body]).each do |label, item|
          case label
          when :caption then figure.caption = Model::Caption.new(inlines: build_inlines(item[:content]))
          when :label then figure.label = item[:argument].to_s.strip
          else
            built = build_block(label, item)
            figure.blocks << built if built
          end
        end
        figure
      end

      # ── inlines ───────────────────────────────────────────────────────

      # `flat_map` because one capture may expand to several inlines (a
      # balanced brace pair becomes its braces plus their content).
      def build_inlines(nodes)
        each_capture(nodes).flat_map { |label, payload| Array(build_inline(label, payload)) }
      end

      def build_inline(label, payload)
        style = INLINE_STYLES[label]
        return style.new(children: build_inlines(payload[:content])) if style

        case label
        when :text then Model::Text.new(content: payload.to_s)
        when :newline, :space then Model::Text.new(content: ' ')
        when :dollar then Model::Text.new(content: '$')
        when :lbrace then Model::Text.new(content: '{')
        when :rbrace then Model::Text.new(content: '}')
        when :braces then brace_inlines(payload[:content])
        when :math then Model::InlineMath.new(content: payload[:content].to_s)
        when :xref then Model::CrossReference.new(target: payload[:argument].to_s.strip)
        when :citation
          Model::Citation.new(
            target: payload[:argument].to_s.strip,
            locator: present_or_nil(payload[:optional])
          )
        when :url then Model::Link.new(target: payload[:argument].to_s.strip)
        when :href
          Model::Link.new(target: payload[:target].to_s.strip,
                          children: build_inlines(payload[:content]))
        when :multicolumn
          Model::Multicolumn.new(colspan: payload[:span].to_s.strip.to_i,
                                 column_spec: payload[:spec].to_s.strip,
                                 children: build_inlines(payload[:content]))
        when :footnote then Model::Footnote.new(children: build_inlines(payload[:content]))
        when :linebreak then Model::LineBreak.new
        when :latex then Model::Text.new(content: 'LaTeX')
        when :tex then Model::Text.new(content: 'TeX')
        when :raw then Model::RawInline.new(content: payload.to_s)
        else
          raise ArgumentError, "unmodelled LaTeX inline capture: #{label}"
        end
      end

      # An absent optional argument is no locator at all, not an empty
      # one: `""` would ride the wire and serialize back as `\cite[]{…}`.
      def present_or_nil(value)
        string = value.to_s.strip
        string.empty? ? nil : string
      end

      # A balanced `{…}` that is not a command argument: the braces are text
      # in the source, so they are text in the model.
      def brace_inlines(content)
        [Model::Text.new(content: '{')] + build_inlines(content) + [Model::Text.new(content: '}')]
      end

      # The body of a `\begin{…}` environment starts after the line ending
      # that follows the opener and ends before the closer's own line, so
      # those two line endings belong to the delimiters, not to the body.
      def environment_body(content)
        content.to_s.sub(/\A\r?\n/, '').sub(/\r?\n\z/, '')
      end

      # The space between `\item` and its text separates marker from content,
      # as does the line ending that precedes the next `\item`.
      def strip_item_padding(blocks)
        first = blocks.first
        strip_inline_padding(first.inlines) if first.is_a?(Model::Paragraph)
        blocks
      end

      # Layout whitespace around a run of inline content (before the first
      # `&` of a cell, after the last one, around an `\item`) separates
      # constructs; it is not part of their content.
      def strip_inline_padding(inlines)
        inlines = inlines.dup
        inlines.shift while inlines.first.is_a?(Model::Text) && inlines.first.content.to_s.strip.empty?
        inlines.pop while inlines.last.is_a?(Model::Text) && inlines.last.content.to_s.strip.empty?
        inlines.first.content = inlines.first.content.to_s.lstrip if inlines.first.is_a?(Model::Text)
        inlines.last.content = inlines.last.content.to_s.rstrip if inlines.last.is_a?(Model::Text)
        inlines
      end

      # Yields every `label => payload` pair of a capture node, flattening
      # the arrays the grammar emits for repeated captures.
      def each_capture(node, &block)
        return enum_for(:each_capture, node) unless block

        case node
        when Hash
          node.each(&block)
        when Array
          node.each { |item| each_capture(item, &block) }
        end
      end
    end
  end
end
