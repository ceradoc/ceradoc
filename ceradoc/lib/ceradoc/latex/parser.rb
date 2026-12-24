# frozen_string_literal: true

require 'parsanol/parg'

module Ceradoc
  module Latex
    # PARG-backed LaTeX tokenizer plus typed model builder. Tokenization is
    # declared in ceradoc-latex.parg; this class constructs the typed
    # Latex::Model::Document and never emits target formats.
    class Parser
      include TableParser

      GRAMMAR_DIR = File.expand_path('../../../grammar', __dir__).freeze
      SOURCE_PATH = File.join(GRAMMAR_DIR, 'ceradoc-latex.parg').freeze
      ARTIFACT_PATH = File.join(GRAMMAR_DIR, 'ceradoc-latex.artifact.json').freeze

      Token = Struct.new(:kind, :value)

      SECTION_LEVELS = {
        'chapter' => 0, 'chapter*' => 0,
        'section' => 1, 'section*' => 1,
        'subsection' => 2, 'subsection*' => 2,
        'subsubsection' => 3, 'subsubsection*' => 3,
        'paragraph' => 4
      }.freeze

      SKIP_COMMANDS = %w[
        usepackage documentclass newcommand renewcommand maketitle
        tableofcontents clearpage newpage noindent hfill vfill
        label bibliographystyle bibliography printbibliography
      ].freeze

      def parse(source)
        raw = artifact.parse('document', source.to_s)
        tokens = normalize_tokens(raw)
        preamble, body = split_document(tokens)
        document = Model::Document.new(blocks: [])
        apply_metadata(document, preamble)
        document.blocks = parse_blocks(body)
        document
      end

      def artifact
        @artifact ||= Parsanol::PARG::Artifact.load(ARTIFACT_PATH)
      end

      private

      def normalize_tokens(raw)
        Array(raw).filter_map do |entry|
          next unless entry.is_a?(Hash)

          if entry.key?(:name)
            Token.new(:command, slice_value(entry[:name]).strip)
          elsif entry.key?(:text)
            Token.new(:text, slice_value(entry[:text]))
          elsif entry.key?(:lbrace) then Token.new(:lbrace, '{')
          elsif entry.key?(:rbrace) then Token.new(:rbrace, '}')
          elsif entry.key?(:lbracket) then Token.new(:lbracket, '[')
          elsif entry.key?(:rbracket) then Token.new(:rbracket, ']')
          elsif entry.key?(:dollar) then Token.new(:dollar, '$')
          elsif entry.key?(:newline) then Token.new(:newline, slice_value(entry[:newline]))
          elsif entry.key?(:comment) then nil
          end
        end
      end

      def slice_value(value)
        value.to_s
      end

      def split_document(tokens)
        index = find_document_begin(tokens)
        return [tokens, tokens] if index.nil?

        preamble = tokens[0...index]
        group_start = index + 1
        _group, after_begin = read_group_from(tokens, group_start)
        content, = extract_environment(tokens, after_begin, 'document')
        [preamble, content || []]
      end

      def find_document_begin(tokens)
        tokens.each_with_index do |token, index|
          next unless token.kind == :command && token.value == 'begin'

          group, = read_group_from(tokens, index + 1)
          return index if group && raw_text(group).strip == 'document'
        end
        nil
      end

      def apply_metadata(document, tokens)
        index = 0
        while index < tokens.length
          token = tokens[index]
          if token.kind == :command && %w[title author date documentclass].include?(token.value)
            cursor = index + 1
            cursor = read_optional_from(tokens, cursor)[1] if tokens[cursor]&.kind == :lbracket
            group, after = read_group_from(tokens, cursor)
            if group
              value = raw_text(group).strip
              case token.value
              when 'title' then document.title = value
              when 'author' then document.author = value
              when 'date' then document.date = value
              when 'documentclass' then document.documentclass = value
              end
              index = after
              next
            end
          end
          index += 1
        end
      end

      # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      def parse_blocks(tokens)
        blocks = []
        inline_tokens = []
        index = 0

        flush = lambda do
          unless inline_tokens.empty?
            inlines = parse_inlines(inline_tokens)
            text = plain_text(inlines)
            unless text.strip.empty?
              blocks << Model::Block.new(type: 'paragraph', content: text,
                                         inlines: inlines)
            end
            inline_tokens = []
          end
        end

        while index < tokens.length
          token = tokens[index]
          case token.kind
          when :command
            name = token.value
            if SECTION_LEVELS.key?(name)
              flush.call
              cursor = index + 1
              cursor = read_optional_from(tokens, cursor)[1] if tokens[cursor]&.kind == :lbracket
              group, after = read_group_from(tokens, cursor)
              title_inlines = group ? parse_inlines(group) : []
              blocks << Model::Block.new(type: 'section', level: SECTION_LEVELS[name],
                                         title: plain_text(title_inlines),
                                         inlines: title_inlines)
              index = after || (index + 1)
            elsif name == '['
              flush.call
              math_content, after = collect_command_delimiter(tokens, index + 1, ']')
              if math_content
                blocks << Model::Block.new(type: 'math',
                                           content: raw_text(math_content),
                                           language: 'latex')
                index = after
              else
                inline_tokens << token
                index += 1
              end
            elsif name == 'begin'
              flush.call
              group, after_begin = read_group_from(tokens, index + 1)
              env = group ? raw_text(group).strip : ''
              content, after = extract_environment(tokens, after_begin, env)
              blocks.concat(parse_environment(env, content || []))
              index = after || after_begin || (index + 1)
            elsif name == 'end'
              group, after = read_group_from(tokens, index + 1)
              index = after || (index + 1)
            elsif name == 'includegraphics'
              flush.call
              idx = index + 1
              _opts, idx = read_optional_from(tokens, idx) if tokens[idx]&.kind == :lbracket
              group, after = read_group_from(tokens, idx)
              blocks << Model::Block.new(type: 'image', src: group ? raw_text(group).strip : '')
              index = after || idx
            elsif SKIP_COMMANDS.include?(name)
              index = skip_command(tokens, index, name)
            elsif name == 'item'
              index += 1
            else
              inline_tokens << token
              index += 1
            end
          when :newline
            lookahead = index + 1
            while lookahead < tokens.length && tokens[lookahead].kind == :text &&
                  tokens[lookahead].value.strip.empty?
              lookahead += 1
            end
            if lookahead < tokens.length && tokens[lookahead].kind == :newline
              flush.call
              index = lookahead + 1
            else
              inline_tokens << token
              index += 1
            end
          when :dollar
            if tokens[index + 1]&.kind == :dollar
              flush.call
              content, after = collect_dollar_block(tokens, index + 2)
              blocks << Model::Block.new(type: 'math', content: raw_text(content),
                                         language: 'latex')
              index = after
            else
              inline_tokens << token
              index += 1
            end
          else
            inline_tokens << token
            index += 1
          end
        end
        flush.call
        blocks
      end
      # rubocop:enable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity

      def parse_environment(env, content)
        case env.downcase
        when 'itemize', 'enumerate', 'description'
          [parse_list(env, content)]
        when 'quote', 'quotation'
          [Model::Block.new(type: 'quote', blocks: parse_blocks(content))]
        when 'verbatim', 'lstlisting'
          [Model::Block.new(type: 'verbatim', content: raw_text(content))]
        when 'equation', 'equation*', 'align', 'align*', 'displaymath', 'math'
          [Model::Block.new(type: 'math', content: raw_text(content), language: 'latex')]
        when 'figure', 'figure*'
          cleaned, caption, label = extract_caption_and_label(content)
          [Model::Block.new(type: 'figure', blocks: parse_blocks(cleaned),
                            caption: caption, label: label)]
        when 'center', 'flushleft', 'flushright'
          [Model::Block.new(type: 'environment', blocks: parse_blocks(content))]
        when 'tabular', 'tabular*', 'longtable'
          [parse_table(content)]
        else
          [Model::Block.new(type: 'raw_environment', title: env,
                            content: raw_text(content), blocks: parse_blocks(content))]
        end
      end

      def skip_command(tokens, index, name)
        cursor = index + 1
        case name
        when 'documentclass', 'usepackage'
          cursor = read_optional_from(tokens, cursor)[1] if tokens[cursor]&.kind == :lbracket
          _group, after = read_group_from(tokens, cursor)
          after || cursor
        when 'newcommand', 'renewcommand'
          _first, after_first = read_group_from(tokens, cursor)
          cursor = after_first || cursor
          cursor = read_optional_from(tokens, cursor)[1] if tokens[cursor]&.kind == :lbracket
          _second, after_second = read_group_from(tokens, cursor)
          after_second || cursor
        when 'label', 'bibliography', 'bibliographystyle'
          _group, after = read_group_from(tokens, cursor)
          after || cursor
        else
          cursor
        end
      end

      def parse_list(env, content)
        items = split_items(content).map do |item_tokens|
          idx = 0
          label = nil
          if item_tokens[idx]&.kind == :lbracket
            label_tokens, idx = read_optional_from(item_tokens, idx)
            label = raw_text(label_tokens).strip
          end
          inner = parse_blocks(item_tokens[idx..].to_a)
          Model::Block.new(type: 'list_item', title: label, blocks: inner)
        end
        Model::Block.new(
          type: env.downcase == 'enumerate' ? 'ordered_list' : 'unordered_list',
          items: items
        )
      end

      def split_items(tokens)
        items = []
        current = nil
        depth = 0
        index = 0
        while index < tokens.length
          token = tokens[index]
          if token.kind == :command && %w[begin].include?(token.value)
            depth += 1
            current << token if current
          elsif token.kind == :command && token.value == 'end'
            depth -= 1 if depth.positive?
            current << token if current
          elsif token.kind == :command && token.value == 'item' && depth.zero?
            items << current if current
            current = []
          elsif current
            current << token
          end
          index += 1
        end
        items << current if current
        items
      end

      def collect_dollar_block(tokens, start)
        content = []
        index = start
        while index < tokens.length
          return [content, index + 2] if tokens[index].kind == :dollar && tokens[index + 1]&.kind == :dollar

          content << tokens[index]
          index += 1
        end
        [content, index]
      end

      # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      def parse_inlines(tokens)
        inlines = []
        index = 0
        while index < tokens.length
          token = tokens[index]
          case token.kind
          when :text
            inlines << Model::Inline.new(type: 'text', content: token.value) unless token.value.empty?
            index += 1
          when :newline
            inlines << Model::Inline.new(type: 'text', content: ' ') unless inlines.empty?
            index += 1
          when :lbrace, :rbrace, :lbracket, :rbracket
            inlines << Model::Inline.new(type: 'text', content: token.value)
            index += 1
          when :dollar
            content, after = collect_inline_math(tokens, index + 1)
            if content
              inlines << Model::Inline.new(type: 'math', content: raw_text(content))
              index = after
            else
              inlines << Model::Inline.new(type: 'text', content: '$')
              index += 1
            end
          when :command
            name = token.value
            if (mapped = formatting_type(name))
              group, after = read_group_from(tokens, index + 1)
              children = group ? parse_inlines(group) : []
              inlines << Model::Inline.new(type: mapped, children: children)
              index = after || (index + 1)
            elsif name == '('
              math_content, after = collect_command_delimiter(tokens, index + 1, ')')
              if math_content
                inlines << Model::Inline.new(type: 'math', content: raw_text(math_content))
                index = after
              else
                inlines << Model::Inline.new(type: 'text', content: '\\(')
                index += 1
              end
            elsif %w[ref eqref autoref].include?(name)
              group, after = read_group_from(tokens, index + 1)
              inlines << Model::Inline.new(type: 'xref', target: group ? raw_text(group).strip : '')
              index = after || (index + 1)
            elsif %w[cite citep citet].include?(name)
              group, after = read_group_from(tokens, index + 1)
              inlines << Model::Inline.new(type: 'citation', target: group ? raw_text(group).strip : '')
              index = after || (index + 1)
            elsif name == 'url'
              group, after = read_group_from(tokens, index + 1)
              inlines << Model::Inline.new(type: 'link', target: group ? raw_text(group).strip : '')
              index = after || (index + 1)
            elsif name == 'href'
              target_group, after_target = read_group_from(tokens, index + 1)
              label_group, after_label = read_group_from(tokens, after_target || (index + 2))
              inlines << Model::Inline.new(
                type: 'link',
                target: target_group ? raw_text(target_group).strip : '',
                children: label_group ? parse_inlines(label_group) : []
              )
              index = after_label || after_target || (index + 1)
            elsif name == 'footnote'
              group, after = read_group_from(tokens, index + 1)
              inlines << Model::Inline.new(type: 'footnote',
                                           children: group ? parse_inlines(group) : [])
              index = after || (index + 1)
            elsif name == 'LaTeX'
              inlines << Model::Inline.new(type: 'text', content: 'LaTeX')
              index += 1
            elsif name == 'TeX'
              inlines << Model::Inline.new(type: 'text', content: 'TeX')
              index += 1
            elsif name == '\\'
              inlines << Model::Inline.new(type: 'linebreak')
              index += 1
            elsif %w[em emsp enspace quad qquad].include?(name)
              inlines << Model::Inline.new(type: 'text', content: ' ')
              index += 1
            else
              # Preserve unknown commands rather than silently dropping content.
              raw = "\\#{name}"
              following = index + 1
              while following < tokens.length && tokens[following].kind == :lbrace
                group, after = read_group_from(tokens, following)
                raw << "{#{raw_text(group)}}"
                following = after
              end
              inlines << Model::Inline.new(type: 'raw', content: raw)
              index = following
            end
          else
            index += 1
          end
        end
        inlines
      end
      # rubocop:enable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity

      def formatting_type(name)
        {
          'textbf' => 'bold', 'textit' => 'italic', 'emph' => 'italic',
          'texttt' => 'monospace', 'underline' => 'underline',
          'textsc' => 'smallcaps', 'sout' => 'strikethrough'
        }[name]
      end

      def collect_inline_math(tokens, start)
        content = []
        index = start
        while index < tokens.length
          return [content, index + 1] if tokens[index].kind == :dollar

          content << tokens[index]
          index += 1
        end
        [nil, start]
      end

      def collect_command_delimiter(tokens, start, close_name)
        content = []
        index = start
        while index < tokens.length
          token = tokens[index]
          return [content, index + 1] if token.kind == :command && token.value == close_name

          content << token
          index += 1
        end
        [nil, start]
      end

      def read_group_from(tokens, start)
        return [nil, start] unless tokens[start]&.kind == :lbrace

        depth = 1
        index = start + 1
        content = []
        while index < tokens.length
          token = tokens[index]
          if token.kind == :lbrace
            depth += 1
          elsif token.kind == :rbrace
            depth -= 1
            return [content, index + 1] if depth.zero?
          end
          content << token
          index += 1
        end
        [content, index]
      end

      def read_optional_from(tokens, start)
        return [nil, start] unless tokens[start]&.kind == :lbracket

        depth = 1
        index = start + 1
        content = []
        while index < tokens.length
          token = tokens[index]
          if token.kind == :lbracket
            depth += 1
          elsif token.kind == :rbracket
            depth -= 1
            return [content, index + 1] if depth.zero?
          end
          content << token
          index += 1
        end
        [content, index]
      end

      def extract_environment(tokens, start, env)
        stack = [env]
        index = start
        content = []
        while index < tokens.length
          token = tokens[index]
          if token.kind == :command && token.value == 'begin'
            group, after = read_group_from(tokens, index + 1)
            name = group ? raw_text(group).strip : ''
            stack << name
            content.concat(tokens[index...after])
            index = after
          elsif token.kind == :command && token.value == 'end'
            group, after = read_group_from(tokens, index + 1)
            name = group ? raw_text(group).strip : ''
            if stack.last == name
              stack.pop
              return [content, after] if stack.empty?
            end
            content.concat(tokens[index...after])
            index = after
          else
            content << token
            index += 1
          end
        end
        [content, index]
      end

      def raw_text(tokens)
        Array(tokens).map do |token|
          case token.kind
          when :command then "\\#{token.value}"
          when :lbrace then '{'
          when :rbrace then '}'
          when :lbracket then '['
          when :rbracket then ']'
          when :dollar then '$'
          when :newline, :text then token.value.to_s
          else ''
          end
        end.join
      end

      def plain_text(inlines)
        Array(inlines).map do |inline|
          if %w[text raw].include?(inline.type)
            inline.content.to_s
          elsif %w[xref citation link].include?(inline.type)
            children = plain_text(inline.children)
            children.empty? ? inline.target.to_s : children
          elsif inline.type == 'math'
            "$#{inline.content}$"
          else
            plain_text(inline.children)
          end
        end.join
      end
    end
  end
end
