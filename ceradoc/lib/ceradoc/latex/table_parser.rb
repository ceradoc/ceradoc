# frozen_string_literal: true

module Ceradoc
  module Latex
    # LaTeX tabular table and figure caption extraction helpers.
    module TableParser
      private

      def extract_caption_and_label(tokens)
        caption = nil
        label = nil
        kept = []
        index = 0
        while index < tokens.length
          token = tokens[index]
          if token.kind == :command && %w[caption label].include?(token.value)
            cursor = index + 1
            cursor = read_optional_from(tokens, cursor)[1] if tokens[cursor]&.kind == :lbracket
            group, after = read_group_from(tokens, cursor)
            if group
              text = plain_text(parse_inlines(group)).strip
              if token.value == 'caption'
                caption = text
              else
                label = text
              end
              index = after || cursor
              next
            end
          end
          kept << token
          index += 1
        end
        [kept, caption, label]
      end

      def parse_table(content)
        tokens = Array(content).dup
        columns = nil
        if tokens.first&.kind == :lbracket
          _opt, after = read_optional_from(tokens, 0)
          tokens = tokens[after..].to_a if after
        end
        if tokens.first&.kind == :lbrace
          spec, after = read_group_from(tokens, 0)
          columns = raw_text(spec) if spec
          tokens = tokens[after..].to_a if after
        end
        valid_rows = split_table_rows(tokens).reject do |cells_list|
          cells_list.all? { |cell_tokens| raw_text(cell_tokens).strip.empty? }
        end
        rows = valid_rows.map do |cells|
          Model::TableRow.new(cells: cells.map do |cell_tokens|
            inlines = parse_inlines(cell_tokens)
            Model::TableCell.new(content: plain_text(inlines).strip, inlines: inlines)
          end)
        end
        Model::Block.new(type: 'table', rows: rows, columns: columns,
                         content: raw_text(content))
      end

      def split_table_rows(tokens)
        rows = []
        row = []
        cell = []
        index = 0

        while index < tokens.length
          token = tokens[index]
          if token.kind == :command && %w[hline toprule midrule bottomrule].include?(token.value)
            index += 1
            next
          elsif token.kind == :command && token.value == 'cline'
            _group, after = read_group_from(tokens, index + 1)
            index = after || (index + 1)
            next
          elsif token.kind == :command && %w[\\ tabularnewline].include?(token.value)
            row << cell
            rows << row
            row = []
            cell = []
          elsif token.kind == :text && token.value.include?('&')
            parts = token.value.split('&', -1)
            parts.each_with_index do |part, idx|
              cell << Ceradoc::Latex::Parser::Token.new(:text, part) unless part.empty?
              next unless idx < parts.length - 1

              row << cell
              cell = []
            end
          else
            cell << token
          end
          index += 1
        end
        row << cell
        rows << row if row.any?(&:any?)
        rows
      end
    end
  end
end
