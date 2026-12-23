# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      # Inline escaping rules shared with the native serializer: stars are
      # escaped (respecting existing backslash escapes), code spans pick a
      # backtick fence longer than any run inside, and text adjacent to an
      # emphasis boundary has its boundary stars escaped.
      module Escaping
        module_function

        def escape_stars(text)
          out = +''
          escaped = false
          text.each_char do |ch|
            out << '\\' if ch == '*' && !escaped
            out << ch
            escaped = ch == '\\' ? !escaped : false
          end
          out
        end

        def code_span(text)
          max_run = 0
          current = 0
          text.each_char do |ch|
            if ch == '`'
              current += 1
              max_run = current if current > max_run
            else
              current = 0
            end
          end
          fence = '`' * (max_run + 1)
          all_spaces = !text.empty? && text.each_char.all?(' ')
          pad = text.start_with?('`') || text.end_with?('`') ||
                (text.start_with?(' ') && text.end_with?(' ') && !all_spaces)
          pad ? "#{fence} #{text} #{fence}" : "#{fence}#{text}#{fence}"
        end

        def escape_boundary_stars(text, escape_leading:, escape_trailing:)
          chars = text.chars
          out = +''
          chars.each_with_index do |ch, idx|
            if ch == '*'
              leading_run = escape_leading && chars[0..idx].all?('*')
              trailing_run = escape_trailing && chars[idx..].all?('*')
              out << '\\' if leading_run || trailing_run
            end
            out << ch
          end
          out
        end
      end
    end
  end
end
