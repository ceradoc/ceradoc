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
        when 'section'
          command = { 1 => 'section', 2 => 'subsection', 3 => 'subsubsection' }[block.level.to_i] || 'paragraph'
          lines << "\\#{command}{#{inline_text(block.inlines)}}"
          lines << ''
        when 'paragraph'
          text = block.inlines && !block.inlines.empty? ? inline_text(block.inlines) : escape(block.content.to_s)
          lines << text
          lines << ''
        when 'ordered_list', 'unordered_list'
          env = block.type == 'ordered_list' ? 'enumerate' : 'itemize'
          lines << "\\begin{#{env}}"
          Array(block.items).each do |item|
            append_list_item(lines, item)
          end
          lines << "\\end{#{env}}"
          lines << ''
        when 'quote'
          lines << '\begin{quote}'
          Array(block.blocks).each { |b| append_block(lines, b) }
          lines << '\end{quote}'
          lines << ''
        when 'verbatim'
          lines << '\begin{verbatim}'
          lines << block.content.to_s
          lines << '\end{verbatim}'
          lines << ''
        when 'math'
          lines << "\\[#{block.content}\\]"
          lines << ''
        when 'image'
          lines << "\\includegraphics{#{escape(block.src)}}"
          lines << ''
        when 'figure'
          lines << '\begin{figure}'
          Array(block.blocks).each { |b| append_block(lines, b) }
          lines << '\end{figure}'
          lines << ''
        when 'environment'
          Array(block.blocks).each { |b| append_block(lines, b) }
        when 'table'
          lines << '\begin{verbatim}'
          lines << block.content.to_s
          lines << '\end{verbatim}'
          lines << ''
        end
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
