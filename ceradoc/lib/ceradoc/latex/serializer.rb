# frozen_string_literal: true

module Ceradoc
  module Latex
    # Serializes the typed LaTeX parsing model. Output is LaTeX only; other
    # targets use CoreModel and their own serializers.
    class Serializer
      def serialize(document)
        model = document.is_a?(Ceradoc::CoreModel::Base) ? Transform::FromCoreModel.transform(document) : document
        lines = []
        lines << "\\documentclass{#{escape(model.documentclass || 'article')}}"
        lines << "\\title{#{escape(model.title)}}" if model.title
        lines << "\\author{#{escape(model.author)}}" if model.author
        lines << "\\date{#{escape(model.date)}}" if model.date
        lines << '\begin{document}'
        lines << ''
        Array(model.blocks).each do |block|
          append_block(lines, block)
        end
        lines << '\end{document}'
        lines.join("\n")
      end

      private

      def append_block(lines, block)
        case block.type
        when 'section' then append_section(lines, block)
        when 'paragraph' then append_paragraph(lines, block)
        when 'ordered_list', 'unordered_list' then append_list_block(lines, block)
        when 'quote' then append_quoted_block(lines, block, 'quote')
        when 'verbatim' then append_verbatim(lines, block)
        when 'math' then append_math(lines, block)
        when 'image' then append_image(lines, block)
        when 'figure' then append_figure(lines, block)
        when 'environment' then append_children(lines, block)
        when 'raw_environment' then append_raw_environment(lines, block)
        when 'table' then append_table_block(lines, block)
        when 'raw'
          lines << block.content.to_s
          lines << ''
        end
      end

      def append_section(lines, block)
        command = { 1 => 'section', 2 => 'subsection', 3 => 'subsubsection' }[block.level.to_i] || 'paragraph'
        lines << "\\#{command}{#{inline_text(block.inlines)}}"
        lines << ''
      end

      def append_paragraph(lines, block)
        text = block.inlines && !block.inlines.empty? ? inline_text(block.inlines) : escape(block.content.to_s)
        lines << text
        lines << ''
      end

      def append_list_block(lines, block)
        env = block.type == 'ordered_list' ? 'enumerate' : 'itemize'
        lines << "\\begin{#{env}}"
        Array(block.items).each { |item| append_list_item(lines, item) }
        lines << "\\end{#{env}}"
        lines << ''
      end

      def append_quoted_block(lines, block, env)
        lines << "\\begin{#{env}}"
        append_children(lines, block)
        lines << "\\end{#{env}}"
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

      def append_image(lines, block)
        if block.caption
          lines << '\begin{figure}'
          lines << "\\includegraphics{#{escape(block.src)}}"
          lines << "\\caption{#{escape(block.caption)}}"
          lines << "\\label{#{escape(block.label)}}" if block.label
          lines << '\end{figure}'
        else
          lines << "\\includegraphics{#{escape(block.src)}}"
          lines << "\\label{#{escape(block.label)}}" if block.label
        end
        lines << ''
      end

      def append_figure(lines, block)
        lines << '\begin{figure}'
        append_children(lines, block)
        lines << "\\caption{#{escape(block.caption)}}" if block.caption
        lines << "\\label{#{escape(block.label)}}" if block.label
        lines << '\end{figure}'
        lines << ''
      end

      def append_children(lines, block)
        Array(block.blocks).each { |child| append_block(lines, child) }
      end

      def append_raw_environment(lines, block)
        lines << "\\begin{#{block.title}}"
        if block.content.to_s.empty?
          append_children(lines, block)
        else
          lines << block.content.to_s
        end
        lines << "\\end{#{block.title}}"
        lines << ''
      end

      def append_table_block(lines, block)
        if block.rows && !block.rows.empty?
          append_table(lines, block)
        else
          lines << '\begin{verbatim}'
          lines << block.content.to_s
          lines << '\end{verbatim}'
          lines << ''
        end
      end

      def append_table(lines, block)
        max_columns = Array(block.rows).map { |row| Array(row.cells).size }.max.to_i
        columns = block.columns.to_s
        columns = 'l' * [max_columns, 1].max if columns.empty?
        lines << "\\begin{tabular}{#{columns}}"
        Array(block.rows).each do |row|
          cells = Array(row.cells).map do |cell|
            if cell.inlines && !cell.inlines.empty?
              inline_text(cell.inlines)
            else
              escape(cell.content.to_s)
            end
          end
          lines << "#{cells.join(' & ')} \\\\"
        end
        lines << '\end{tabular}'
        lines << ''
      end

      def append_list_item(lines, item)
        label = item.title ? "[#{item.title}]" : ''
        blocks = Array(item.blocks)
        first = blocks.first
        if first && first.type == 'paragraph'
          lines << "\\item#{label} #{blocks_text(first)}"
          blocks = blocks.drop(1)
        else
          lines << "\\item#{label}"
        end
        blocks.each do |child|
          if child.type == 'paragraph'
            lines << blocks_text(child)
          else
            append_block(lines, child)
          end
        end
      end

      def blocks_text(block)
        return inline_text(block.inlines) if block.type == 'paragraph' && block.inlines && !block.inlines.empty?

        block.content.to_s
      end

      def inline_text(inlines)
        Array(inlines).map { |inline| inline_latex(inline) }.join
      end

      def inline_latex(inline)
        case inline.type
        when 'text' then escape(inline.content.to_s)
        when 'raw' then inline.content.to_s
        when 'bold' then "\\textbf{#{inline_text(inline.children)}}"
        when 'italic' then "\\emph{#{inline_text(inline.children)}}"
        when 'monospace' then "\\texttt{#{inline_text(inline.children)}}"
        when 'underline' then "\\underline{#{inline_text(inline.children)}}"
        when 'strikethrough' then "\\sout{#{inline_text(inline.children)}}"
        when 'xref' then "\\ref{#{escape(inline.target)}}"
        when 'citation' then "\\cite{#{escape(inline.target)}}"
        when 'link'
          label = inline_text(inline.children)
          label.empty? ? "\\url{#{escape(inline.target)}}" : "\\href{#{escape(inline.target)}}{#{label}}"
        when 'math' then "$#{inline.content}$"
        when 'footnote' then "\\footnote{#{inline_text(inline.children)}}"
        when 'linebreak' then '\\\\'
        else escape(inline.children.to_a.map { |c| inline_latex(c) }.join)
        end
      end

      def escape(value)
        value.to_s
      end
    end
  end
end
