# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # The AsciiDoc PSV cell format specifier that precedes a table cell's
    # `|`: `[colspan][.rowspan][+][halign][.valign][style][*]`.
    #
    # The Selagraph model keeps the specifier verbatim on
    # {Model::TableCell#format}; converting to CoreModel reads its typed
    # parts here and {Transform::FromCoreModel} renders the same spelling
    # back from those parts, so the two directions share one definition of
    # the syntax.
    class TableCellFormat
      # AsciiDoc cell style characters and the CoreModel style names.
      STYLE_NAMES = {
        'd' => 'default', 's' => 'strong', 'e' => 'emphasis',
        'm' => 'monospace', 'a' => 'asciidoc', 'l' => 'literal',
        'v' => 'verse'
      }.freeze
      STYLE_CHARS = STYLE_NAMES.invert.freeze

      HORIZONTAL_ALIGNMENTS = { '<' => 'left', '^' => 'center', '>' => 'right' }.freeze
      VERTICAL_ALIGNMENTS = { '<' => 'top', '^' => 'middle', '>' => 'bottom' }.freeze

      class << self
        # Leading digits before the span `+` / `.rowspan`.
        def colspan(format)
          match = format.to_s.match(/\A(\d+)/)
          match && match[1].to_i > 1 ? match[1].to_i : nil
        end

        # `.digits` (the leading dot distinguishes a row span from the
        # horizontal alignment that follows the `+`).
        def rowspan(format)
          match = format.to_s.match(/\.(\d+)/)
          match && match[1].to_i > 1 ? match[1].to_i : nil
        end

        def alignment(format)
          char = format.to_s.match(/(?<!\.)([<^>])/)&.[](1)
          HORIZONTAL_ALIGNMENTS[char]
        end

        def vertical_alignment(format)
          char = format.to_s.match(/\.([<^>])/)&.[](1)
          VERTICAL_ALIGNMENTS[char]
        end

        def style(format)
          STYLE_NAMES[format.to_s[/[dsemalv]/]]
        end

        def header?(format)
          format.to_s.include?('h')
        end

        def render(colspan: nil, rowspan: nil, alignment: nil, vertical_alignment: nil,
                   style: nil, header: false)
          spec = +''
          spec << span_spec(colspan, rowspan)
          spec << HORIZONTAL_ALIGNMENTS.key(alignment).to_s
          vchar = VERTICAL_ALIGNMENTS.key(vertical_alignment)
          spec << ".#{vchar}" if vchar
          spec << STYLE_CHARS[style].to_s
          spec << 'h' if header
          spec.empty? ? nil : spec
        end

        private

        def span_spec(colspan, rowspan)
          span = +''
          span << colspan.to_i.to_s if colspan.to_i > 1
          span << ".#{rowspan.to_i}" if rowspan.to_i > 1
          span << '+' unless span.empty?
          span
        end
      end
    end
  end
end
