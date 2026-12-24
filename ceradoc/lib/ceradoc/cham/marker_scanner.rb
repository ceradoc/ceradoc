# frozen_string_literal: true

module Ceradoc
  module Cham
    # CHAM zero-width marker scanning: turns {N}/{/N} tokens into marker
    # ranges with source line/column locations and typed diagnostics.
    module MarkerScanner
      private

      def parse_markers(source, line_start: 1)
        positions = []
        chars = []
        index = 0
        while index < source.length
          if source[index] == '{'
            close_index = source.index('}', index)
            if close_index
              inner = source[(index + 1)...close_index]
              parsed = marker_token(inner)
              if parsed
                line, column = line_column(source, index, line_start)
                positions << { id: parsed[:id], type: parsed[:type],
                               offset: chars.length, line: line, column: column }
                index = close_index + 1
                next
              elsif malformed_marker_inner?(inner)
                line, column = line_column(source, index, line_start)
                add_diagnostic('CHAM007', "malformed CHAM marker {#{inner}}",
                               line: line, column: column)
              end
            elsif malformed_marker_start?(source, index)
              line, column = line_column(source, index, line_start)
              add_diagnostic('CHAM007', 'unclosed CHAM marker', line: line, column: column)
            end
          end
          chars << source[index]
          index += 1
        end
        [chars.join, positions]
      end

      def malformed_marker_inner?(inner)
        inner.start_with?('/') || inner.match?(/\A\d/)
      end

      def malformed_marker_start?(source, index)
        source[(index + 1)..].to_s.match?(%r{\A/?\d})
      end

      def line_column(source, index, line_start)
        prefix = source[0...index]
        line = line_start + prefix.count("\n")
        last_newline = prefix.rindex("\n")
        column = last_newline.nil? ? index + 1 : index - last_newline
        [line, column]
      end

      def marker_token(inner)
        if inner.start_with?('/')
          number = inner[1..]
          return { id: number.to_i, type: :close } if number.match?(/\A\d+\z/)
        elsif inner.match?(/\A\d+\z/)
          return { id: inner.to_i, type: :open }
        end
        nil
      end

      def extract_markers(positions, clean, flat_text, section_index, block_index,
                          block_index_in_section = nil)
        open_positions = {}
        close_positions = {}
        positions.each do |pos|
          if pos[:type] == :open
            if open_positions[pos[:id]]
              add_diagnostic('CHAM003', "duplicate CHAM marker ID #{pos[:id]}",
                             line: pos[:line], column: pos[:column])
            end
            open_positions[pos[:id]] = pos
          else
            close_positions[pos[:id]] = pos
          end
        end

        (open_positions.keys | close_positions.keys).filter_map do |id|
          open_pos = open_positions[id]
          close_pos = close_positions[id]
          open_offset = open_pos && open_pos[:offset]
          close_offset = close_pos && close_pos[:offset]
          if open_offset && close_offset && close_offset >= open_offset
            flat_open = clean[0, open_offset].to_s.delete("\n").length
            flat_close = clean[0, close_offset].to_s.delete("\n").length
            Model::Marker.new(
              id: id, section_index: section_index, block_index: block_index,
              block_index_in_section: block_index_in_section,
              offset: flat_open, length: flat_close - flat_open,
              text: flat_text[flat_open, flat_close - flat_open],
              line: open_pos[:line], column: open_pos[:column]
            )
          elsif open_pos
            add_diagnostic('CHAM007', "unclosed CHAM marker {#{id}}",
                           line: open_pos[:line], column: open_pos[:column])
            nil
          else
            add_diagnostic('CHAM007', "unexpected closing marker {/#{id}}",
                           line: close_pos[:line], column: close_pos[:column])
            flat_close = clean[0, close_offset].to_s.delete("\n").length
            Model::Marker.new(
              id: id, section_index: section_index, block_index: block_index,
              block_index_in_section: block_index_in_section,
              offset: flat_close, length: 0,
              line: close_pos[:line], column: close_pos[:column]
            )
          end
        end
      end
    end
  end
end
