# frozen_string_literal: true

module Ceradoc
  module NativeMarkup
    # Line-oriented canonicalizer for native-language markup input. Every
    # rule is opt-in through the profile: literal prose punctuation is only
    # touched when it appears in a markup position, and verbatim blocks are
    # passed through unchanged.
    class Normalizer
      def initialize(profile:, format:)
        @profile = profile
        @format = normalize_format(format)
        @fence_char = nil
        @fence_length = 0
        @verbatim_delimiter = nil
        @in_asciidoc_table = false
      end

      def call(text)
        return text if text.nil? || text.empty?

        text.each_line.map { |line| normalize_line(line) }.join
      end

      private

      attr_reader :profile, :format

      def normalize_format(value)
        case value.to_sym
        when :asciidoc, :adoc then :asciidoc
        when :markdown, :md then :markdown
        else
          raise ArgumentError, "Native markup profile is not supported for format: #{value.inspect}"
        end
      end

      def asciidoc? = format == :asciidoc
      def markdown? = format == :markdown

      def normalize_line(line)
        content, ending = split_line(line)
        return normalize_fence_content(content, ending) if @fence_char
        return normalize_verbatim_content(content, ending) if @verbatim_delimiter

        if markdown? && (fence = fence_opening(content))
          @fence_char = fence[:char]
          @fence_length = fence[:length]
          return fence[:line] + ending
        end

        if asciidoc? && (table = asciidoc_table_delimiter(content))
          @in_asciidoc_table = !@in_asciidoc_table
          return table + ending
        end

        if (delimiter = canonical_delimiter_line(content))
          return start_delimiter_block(delimiter) + ending
        end

        return normalize_blank_line(content) + ending if blank_line?(content)

        structural = asciidoc? ? normalize_asciidoc_line(content) : normalize_markdown_line(content)
        normalize_inline(structural) + ending
      end

      def split_line(line)
        if line.end_with?("\r\n")
          [line[0...-2], "\r\n"]
        elsif line.end_with?("\n")
          [line[0...-1], "\n"]
        elsif line.end_with?("\r")
          [line[0...-1], "\r"]
        else
          [line, '']
        end
      end

      def blank_line?(content)
        content.match?(/\A[ \t#{space_char}]*\z/)
      end

      def normalize_blank_line(content)
        native = profile.native_space
        native && !native.empty? && content.include?(native) ? '' : content
      end

      def canonical_delimiter_line(content)
        indent = content[/\A[ \t]*/]
        body = content[indent.length..].to_s.sub(/[ \t#{space_char}]+\z/, '')
        return nil if body.empty?

        mapped = map_delimiter_chars(body)
        return nil unless mapped.each_char.uniq.length == 1
        return nil unless profile.delimiter_alphabet.include?(mapped[0])

        indent + mapped
      end

      def map_delimiter_chars(body)
        body.each_char.map { |char| profile.delimiter_chars.fetch(char, char) }.join
      end

      def start_delimiter_block(delimiter)
        @verbatim_delimiter = delimiter if asciidoc? && asciidoc_literal_delimiter?(delimiter)
        delimiter
      end

      def asciidoc_literal_delimiter?(delimiter)
        delimiter.lstrip.match?(%r{\A(?:-{4,}|\.{4,}|\+{4,}|/{4,})\z})
      end

      def normalize_verbatim_content(content, ending)
        delimiter = canonical_delimiter_line(content)
        if delimiter && delimiter == @verbatim_delimiter
          @verbatim_delimiter = nil
          return delimiter + ending
        end

        content + ending
      end

      def asciidoc_table_delimiter(content)
        indent = content[/\A[ \t]*/]
        body = content[indent.length..].to_s.sub(/[ \t#{space_char}]+\z/, '')
        return nil if body.empty?

        mapped = map_delimiter_chars(body)
        return nil unless mapped.match?(/\A\|={3,}\z/)

        indent + mapped
      end

      def fence_opening(content)
        indent = content[/\A[ \t]{0,3}/]
        rest = content[indent.length..].to_s
        match = /\A([｀`]{3,}|[～~]{3,})(.*)\z/.match(rest)
        return nil unless match

        marker = canonical_fence(match[1])
        return nil unless marker

        { line: indent + marker + match[2], char: marker[0], length: marker.length }
      end

      def canonical_fence(raw)
        mapped = raw.each_char.map { |char| profile.fence_chars.fetch(char, char) }.join
        return nil unless mapped.each_char.uniq.length == 1
        return nil unless %w[` ~].include?(mapped[0])

        mapped
      end

      def normalize_fence_content(content, ending)
        closing = closing_fence(content)
        if closing
          @fence_char = nil
          @fence_length = 0
          return closing + ending
        end

        content + ending
      end

      def closing_fence(content)
        indent = content[/\A[ \t]{0,3}/]
        rest = content[indent.length..].to_s
        match = /\A([｀`～~]{3,})[ \t]*\z/.match(rest)
        return nil unless match

        marker = canonical_fence(match[1])
        return nil unless marker && marker[0] == @fence_char && marker.length >= @fence_length

        indent + marker
      end

      def normalize_asciidoc_line(line)
        line = line.tr('｜', '|').tr('＋', '+') if @in_asciidoc_table
        line = normalize_asciidoc_comment(line)
        line = normalize_asciidoc_attribute_entry(line)
        line = normalize_asciidoc_heading(line)
        line = normalize_asciidoc_caption(line)
        line = normalize_asciidoc_block_attribute_line(line)
        normalize_asciidoc_list_line(line)
      end

      def normalize_asciidoc_comment(line)
        line.sub(/\A([ \t]*)／／/, '\1//')
      end

      def normalize_asciidoc_attribute_entry(line)
        match = /\A：([^：:]+)：(.*)\z/.match(line)
        return line unless match

        name = normalize_attribute_content(match[1])
        value = match[2]
        value = " #{value.sub(/\A[ \t#{space_char}]+/, '')}" if separator?(value)
        ":#{name}:#{value}"
      end

      def normalize_asciidoc_heading(line)
        indent = line[/\A[ \t]*/]
        rest = line[indent.length..].to_s
        match = /\A([=＝]+)(.*)\z/.match(rest)
        return line unless match

        marker = match[1]
        after = match[2]
        return line unless marker.include?('＝') || separator?(after)

        body = strip_markup_separator(after)
        return line if body.empty?

        "#{indent}#{'=' * marker.length} #{body}"
      end

      def normalize_asciidoc_caption(line)
        indent = line[/\A[ \t]*/]
        body = line[indent.length..].to_s
        first = body[0]
        return line unless first && profile.caption_markers.include?(first)

        rest = body[1..].to_s
        return line if rest.empty? || separator?(rest)

        "#{indent}.#{rest}"
      end

      def normalize_asciidoc_block_attribute_line(line)
        indent = line[/\A[ \t]*/]
        body = line[indent.length..].to_s.sub(/[ \t#{space_char}]+\z/, '')
        pairs = { '【' => '】', '「' => '」', '［' => '］' }
        closer = pairs[body[0]]
        return line unless closer && body.end_with?(closer)

        inner = body[1...-1]
        return line unless attribute_list_candidate?(inner, permissive: true)

        "#{indent}[#{normalize_attribute_content(inner)}]"
      end

      def normalize_asciidoc_list_line(line)
        line = normalize_unordered_list(line)
        normalize_ordered_list(line)
      end

      def normalize_unordered_list(line)
        indent = line[/\A[ \t]*/]
        rest = line[indent.length..].to_s
        match = /\A([^ \t#{space_char}]+)([ \t#{space_char}]+)(.*)\z/.match(rest)
        return line unless match

        marker = match[1]
        canonical = marker.each_char.map { |char| profile.list_marker(char) }
        return line if canonical.any?(&:nil?)

        "#{indent}#{canonical.join} #{match[3]}"
      end

      def normalize_ordered_list(line)
        indent = line[/\A[ \t]*/]
        rest = line[indent.length..].to_s
        match = /\A([0-9０-９]+)([.．、。]|[)）])(.*)\z/.match(rest)
        return line unless match

        punctuation = ordered_punctuation(match[2])
        after = match[3]
        return line unless punctuation
        return line if after.empty?
        return line unless separator?(after) || native_ordered_punctuation?(match[2])

        digits = profile.ascii_digits(match[1])
        content = strip_markup_separator(after)
        "#{indent}#{digits}#{punctuation} #{content}"
      end

      def native_ordered_punctuation?(char)
        ['．', '、', '。', '）'].include?(char)
      end

      def ordered_punctuation(char)
        return '.' if ['.', '．', '、', '。'].include?(char)
        return markdown? ? ')' : nil if [')', '）'].include?(char)

        nil
      end

      def normalize_markdown_line(line)
        line = normalize_markdown_table_delimiter(line)
        line = line.tr('｜', '|')
        line = normalize_markdown_heading(line)
        line = normalize_markdown_blockquote(line)
        line = normalize_unordered_list(line)
        normalize_ordered_list(line)
      end

      def normalize_markdown_table_delimiter(line)
        candidate = line.tr('｜', '|')
                        .each_char.map do |char|
          if '－ー—–−'.include?(char)
            '-'
          elsif char == '：'
            ':'
          else
            char
          end
        end.join
        return candidate if candidate.match?(/\A[ \t]*\|?[ \t]*:?-{3,}:?[ \t]*(?:\|[ \t]*:?-{3,}:?[ \t]*)+\|?[ \t]*\z/)

        line
      end

      def normalize_markdown_heading(line)
        indent = line[/\A[ \t]*/]
        rest = line[indent.length..].to_s
        match = /\A([#＃]+)(.*)\z/.match(rest)
        return line unless match

        marker = match[1]
        after = match[2]
        return line unless marker.include?('＃') || separator?(after)

        body = strip_markup_separator(after)
        return line if body.empty?

        "#{indent}#{'#' * marker.length} #{body}"
      end

      def normalize_markdown_blockquote(line)
        indent = line[/\A[ \t]*/]
        rest = line[indent.length..].to_s
        match = /\A([>＞]+)(.*)\z/.match(rest)
        return line unless match

        marker = match[1]
        after = match[2]
        return line unless marker.include?('＞') || separator?(after)

        body = strip_markup_separator(after)
        ascii_marker = '>' * marker.length
        body.empty? ? "#{indent}#{ascii_marker}" : "#{indent}#{ascii_marker} #{body}"
      end

      def separator?(text)
        text.match?(/\A[ \t#{space_char}]+/)
      end

      def space_char
        native = profile.native_space
        native && !native.empty? ? Regexp.escape(native) : ''
      end

      def strip_markup_separator(text)
        text.sub(/\A[ \t#{space_char}]+/, '')
      end

      def normalize_inline(line)
        store = []
        line = protect_code_spans(line, store)
        line = normalize_paired_markers(line, store)
        line = protect_code_spans(line, store)
        line = normalize_bracket_aliases(line)
        line = line.tr('｜', '|')
        line = asciidoc? ? normalize_asciidoc_inline(line) : normalize_markdown_inline(line)
        restore_placeholders(line, store)
      end

      def normalize_asciidoc_inline(line)
        line = normalize_asciidoc_macro_attributes(line)
        normalize_asciidoc_attribute_lists(line)
      end

      def normalize_markdown_inline(line)
        line = line.gsub(/\]（([^）\n]*)）/) { "](#{Regexp.last_match(1)})" }
        line.gsub(/！(?=\[)/, '!')
      end

      def normalize_bracket_aliases(line)
        profile.bracket_aliases.each { |native, ascii| line = line.gsub(native, ascii) }
        line
      end

      def normalize_asciidoc_macro_attributes(line)
        target = %r{(?:[A-Za-z][A-Za-z0-9+.-]*:[^\s\[\]{}【】「」《》]+|[A-Za-z][A-Za-z0-9+.-]*://[^\s\[\]{}【】「」《》]+)}
        line.gsub(/(#{target})(?:【([^】]*)】|「([^」]*)」|《([^》]*)》)/) do
          prefix = Regexp.last_match(1)
          inner = [2, 3, 4].map { |index| Regexp.last_match(index) }.compact.first
          "#{prefix}[#{normalize_attribute_content(inner)}]"
        end
      end

      def normalize_asciidoc_attribute_lists(line)
        line.gsub(/\[([^\[\]\n]*)\]/) do |match|
          inner = Regexp.last_match(1)
          if native_attribute_content?(inner) && attribute_list_candidate?(inner)
            "[#{normalize_attribute_content(inner)}]"
          else
            match
          end
        end
      end

      def native_attribute_content?(inner)
        inner.each_char.any? { |char| profile.attribute_replacements.key?(char) }
      end

      def attribute_list_candidate?(inner, permissive: false)
        trimmed = inner.strip
        return false if trimmed.empty?
        return true if trimmed.match?(/[=＝"“”]/)

        tokens = trimmed.split(/[，,、]/)
        return ascii_attribute_token?(trimmed) if tokens.length == 1
        return false if tokens.any? { |token| token.strip.empty? }
        return true if permissive

        tokens.all? { |token| ascii_attribute_token?(token.strip) }
      end

      def ascii_attribute_token?(token)
        token.match?(/\A[Ａ-Ｚａ-ｚA-Za-z][Ａ-Ｚａ-ｚA-Za-z0-9０-９_.-]*\z/)
      end

      def normalize_attribute_content(inner)
        inner.each_char.map { |char| profile.attribute_replacement(char) }.join
      end

      def normalize_paired_markers(line, store)
        profile.paired_markers.each do |native, ascii|
          escaped = Regexp.escape(native)
          pattern = /(#{escaped}+)([^\s#{escaped}](?:[^#{escaped}\n]*?[^\s#{escaped}])?)\1/
          line = line.gsub(pattern) do
            length = Regexp.last_match(1).length
            "#{ascii * length}#{Regexp.last_match(2)}#{ascii * length}"
          end
          line = protect_code_spans(line, store) if ascii == '`'
        end
        line
      end

      def protect_code_spans(line, store)
        line.gsub(/(`+)([^`\n]*?)\1/) do |match|
          placeholder = "\uE000#{store.length}\uE001"
          store << match
          placeholder
        end
      end

      def restore_placeholders(line, store)
        line.gsub(/\uE000(\d+)\uE001/) { store[Regexp.last_match(1).to_i] }
      end
    end
  end
end
