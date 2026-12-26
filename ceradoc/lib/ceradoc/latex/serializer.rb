# frozen_string_literal: true

module Ceradoc
  module Latex
    # Serializes the typed LaTeX model back to LaTeX source. Input is the
    # LaTeX model only: converting from CoreModel is Transform's job
    # (Ceradoc::Latex.serialize does transform-then-serialize, the same seam
    # Markdown and AsciiDoc keep). Dispatch is on the model class.
    class Serializer
      SECTION_COMMANDS = { 0 => 'chapter', 1 => 'section', 2 => 'subsection', 3 => 'subsubsection' }.freeze

      def serialize(document)
        raise ArgumentError, "expected #{Model::Document}, got #{document.class}" unless document.is_a?(Model::Document)

        lines = []
        append_metadata(lines, document.metadata || Model::Metadata.new)
        Array(document.blocks).each { |block| append_block(lines, block) }
        lines << '\end{document}'
        lines.join("\n")
      end

      private

      # Only an explicit `\documentclass` is written: a fragment with none
      # must not gain one on re-parse (a synthesized preamble changes the
      # document metadata and stops the model being a fixed point).
      def append_metadata(lines, metadata)
        lines << "\\documentclass{#{escape(metadata.document_class)}}" if metadata.document_class
        lines << "\\title{#{escape(metadata.title)}}" if metadata.title
        lines << "\\author{#{escape(metadata.author)}}" if metadata.author
        lines << "\\date{#{escape(metadata.date)}}" if metadata.date
        lines << '\begin{document}'
        lines << ''
      end

      def append_block(lines, block)
        case block
        when Model::Section then append_section(lines, block)
        when Model::Paragraph then append_paragraph(lines, block)
        when Model::OrderedList then append_list(lines, block, 'enumerate')
        when Model::UnorderedList then append_list(lines, block, 'itemize')
        when Model::DescriptionList then append_list(lines, block, 'description')
        when Model::QuoteBlock then append_environment(lines, block, 'quote')
        when Model::Verbatim then append_verbatim(lines, block)
        when Model::MathBlock then append_math(lines, block)
        when Model::Image then append_image(lines, block)
        when Model::Figure then append_figure(lines, block)
        when Model::Environment then append_environment(lines, block, block.name)
        when Model::RawEnvironment then append_raw_environment(lines, block)
        when Model::Table then append_table(lines, block)
        when Model::RawBlock
          lines << block.content.to_s
          lines << ''
        else
          raise ArgumentError, "unmodelled LaTeX block: #{block.class}"
        end
      end

      def append_blocks(lines, blocks)
        Array(blocks).each { |block| append_block(lines, block) }
      end

      # The grammar reads a section's `\label` only when it follows the
      # heading command immediately (`\section{Title}\label{id}`), so the
      # label is written on the same line.
      def append_section(lines, section)
        command = SECTION_COMMANDS[section.level.to_i] || 'paragraph'
        heading = "\\#{command}{#{inline_text(section.inlines)}}"
        heading += "\\label{#{escape(section.label)}}" if section.label
        lines << heading
        lines << ''
      end

      def append_paragraph(lines, paragraph)
        lines << inline_text(paragraph.inlines)
        lines << ''
      end

      def append_list(lines, list, environment)
        lines << "\\begin{#{environment}}"
        Array(list.items).each { |item| append_list_item(lines, item) }
        lines << "\\end{#{environment}}"
        lines << ''
      end

      def append_list_item(lines, item)
        label = item.label ? "[#{escape(item.label)}]" : ''
        blocks = Array(item.blocks)
        first = blocks.first
        if first.is_a?(Model::Paragraph)
          lines << "\\item#{label} #{inline_text(first.inlines)}"
          blocks = blocks.drop(1)
        else
          lines << "\\item#{label}"
        end
        blocks.each do |child|
          if child.is_a?(Model::Paragraph)
            # A blank line keeps an attached paragraph from being read as a
            # continuation of the item's first line.
            lines << ''
            lines << inline_text(child.inlines)
          else
            append_block(lines, child)
          end
        end
      end

      def append_environment(lines, block, environment)
        lines << "\\begin{#{environment}}"
        append_blocks(lines, block.blocks)
        lines << "\\end{#{environment}}"
        lines << ''
      end

      def append_verbatim(lines, block)
        lines << '\begin{verbatim}'
        lines << block.content.to_s
        lines << '\end{verbatim}'
        lines << ''
      end

      def append_math(lines, block)
        lines << "\\[#{block.content}\\]"
        lines << ''
      end

      def append_image(lines, image)
        if image.caption
          append_float(lines, "\\includegraphics{#{escape(image.src)}}", image.caption, image.label)
        else
          lines << "\\includegraphics{#{escape(image.src)}}"
          lines << "\\label{#{escape(image.label)}}" if image.label
          lines << ''
        end
      end

      def append_figure(lines, figure)
        body = []
        append_blocks(body, figure.blocks)
        append_float(lines, body.join("\n"), figure.caption, figure.label)
      end

      def append_float(lines, body, caption, label)
        lines << '\begin{figure}'
        lines << body
        lines << "\\caption{#{inline_text(caption.inlines)}}" if caption
        lines << "\\label{#{escape(label)}}" if label
        lines << '\end{figure}'
        lines << ''
      end

      def append_raw_environment(lines, block)
        lines << "\\begin{#{block.name}}"
        lines << block.content.to_s unless block.content.to_s.empty?
        lines << "\\end{#{block.name}}"
        lines << ''
      end

      def append_table(lines, table)
        columns = table.columns.to_s
        columns = 'l' * [Array(table.rows).map { |row| row.cells.size }.max.to_i, 1].max if columns.empty?
        lines << "\\begin{tabular}{#{columns}}"
        Array(table.rows).each do |row|
          cells = Array(row.cells).map { |cell| inline_text(cell.inlines) }
          lines << "#{cells.join(' & ')} \\\\"
        end
        lines << '\end{tabular}'
        lines << ''
      end

      def inline_text(inlines)
        Array(inlines).map { |inline| inline_latex(inline) }.join
      end

      def inline_latex(inline)
        case inline
        when Model::Text then escape(inline.content.to_s)
        when Model::RawInline then inline.content.to_s
        when Model::Bold then "\\textbf{#{inline_text(inline.children)}}"
        when Model::Italic then "\\emph{#{inline_text(inline.children)}}"
        when Model::Monospace then "\\texttt{#{inline_text(inline.children)}}"
        when Model::Underline then "\\underline{#{inline_text(inline.children)}}"
        when Model::Smallcaps then "\\textsc{#{inline_text(inline.children)}}"
        when Model::Strikethrough then "\\sout{#{inline_text(inline.children)}}"
        when Model::CrossReference then "\\ref{#{escape(inline.target)}}"
        when Model::Citation then "\\cite#{optional_argument(inline.locator)}{#{escape(inline.target)}}"
        when Model::Link
          label = inline_text(inline.children)
          label.empty? ? "\\url{#{escape(inline.target)}}" : "\\href{#{escape(inline.target)}}{#{label}}"
        when Model::Multicolumn
          "\\multicolumn{#{inline.colspan}}{#{escape(inline.column_spec)}}{#{inline_text(inline.children)}}"
        when Model::InlineMath then "$#{inline.content}$"
        when Model::Footnote then "\\footnote{#{inline_text(inline.children)}}"
        when Model::LineBreak then '\\\\'
        else
          raise ArgumentError, "unmodelled LaTeX inline: #{inline.class}"
        end
      end

      # The `[…]` of an optional argument, or nothing when the model carries
      # no value for it.
      def optional_argument(value)
        value.to_s.empty? ? '' : "[#{escape(value)}]"
      end

      def escape(value)
        value.to_s
      end
    end
  end
end
