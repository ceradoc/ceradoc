# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Expression
      # Expression text -> typed AST ({Model} expression nodes).
      #
      #   expression  := or
      #   or          := and ( "or" and )*
      #   and         := not ( "and" not )*
      #   not         := "not" not | comparison
      #   comparison  := postfix ( ( "~=" | "==" | "!=" | ">=" | "<=" | ">" | "<" ) postfix )?
      #   postfix     := atom ( "." ident | "(" args ")" | "[" expression "]" )*
      #   atom        := STRING | INTEGER | "true" | "false" | "nil"
      #                | "for" ident "in" expression [ "where" expression ] "{" body "}"
      #                | "(" expression ")" | ident
      #
      # The parser is total over the expression language it defines: text it
      # cannot read raises {ParseError}, which callers turn into a diagnostic.
      class Parser
        Token = Struct.new(:type, :value, :position)

        KEYWORDS = %w[for in where and or not true false nil].freeze
        OPERATORS = %w[~= == != >= <= > <].freeze
        IDENT_START = /[A-Za-z_]/
        IDENT_CHAR = /[A-Za-z0-9_-]/

        class << self
          def parse(text)
            new(text).parse
          end
        end

        def initialize(text)
          @text = text.to_s
          @tokens = tokenize(@text)
          @index = 0
        end

        def parse
          return nil if at_end?

          expression = parse_or
          raise ParseError, "unexpected #{current.value.inspect} at position #{current.position}" unless at_end?

          expression
        end

        private

        # ---- tree construction ----

        def parse_or
          node = parse_and
          while keyword?('or')
            advance
            node = Model::BinaryExpression.new(operator: 'or', left: node, right: parse_and)
          end
          node
        end

        def parse_and
          node = parse_not
          while keyword?('and')
            advance
            node = Model::BinaryExpression.new(operator: 'and', left: node, right: parse_not)
          end
          node
        end

        def parse_not
          return parse_comparison unless keyword?('not')

          advance
          Model::UnaryExpression.new(operator: 'not', operand: parse_not)
        end

        def parse_comparison
          left = parse_postfix
          return left unless comparison_operator?

          operator = advance.value
          Model::BinaryExpression.new(operator: operator, left: left, right: parse_postfix)
        end

        def parse_postfix
          node = parse_atom
          loop do
            if dot?
              advance
              node = append_step(node, expect_ident)
            elsif lparen?
              node = parse_call(node)
            elsif lbracket?
              node = append_predicate(node, parse_bracketed_predicate)
            else
              break
            end
          end
          node
        end

        def parse_atom
          token = current
          case token.type
          when :string, :integer
            advance
            literal(token, token.type.to_s)
          when :keyword
            parse_keyword_atom(token)
          when :ident
            advance
            Model::PathExpression.new(steps: [Model::PathStep.new(name: token.value)])
          when :lparen
            advance
            expression = parse_or
            expect(:rparen)
            expression
          when :lbracket
            parse_list
          else
            raise ParseError, "unexpected #{token.value.inspect} at position #{token.position}"
          end
        end

        def parse_keyword_atom(token)
          case token.value
          when 'true', 'false'
            advance
            literal(token, 'boolean')
          when 'nil'
            advance
            literal(token, 'nil')
          when 'for'
            parse_for
          else
            raise ParseError, "unexpected #{token.value.inspect} at position #{token.position}"
          end
        end

        def literal(token, literal_type)
          value = token.type == :integer ? token.value.to_s : token.value
          Model::LiteralExpression.new(value: value, literal_type: literal_type)
        end

        def parse_for
          expect_keyword('for')
          variable = expect_ident
          expect_keyword('in')
          source = parse_or
          where = parse_where
          body = parse_for_body
          Model::ForExpression.new(variable: variable, source: source, where: where, body: body)
        end

        def parse_where
          return nil unless keyword?('where')

          advance
          parse_or
        end

        def parse_for_body
          expect(:lbrace)
          body = []
          until rbrace?
            body << parse_or
            advance if current.type == :semicolon
          end
          expect(:rbrace)
          body
        end

        def parse_call(node)
          name = callable_name(node)
          expect(:lparen)
          arguments = parse_arguments
          Model::CallExpression.new(name: name, arguments: arguments)
        end

        def parse_arguments
          arguments = []
          unless rparen?
            loop do
              arguments << parse_or
              break unless current.type == :comma

              advance
            end
          end
          expect(:rparen)
          arguments
        end

        def parse_list
          expect(:lbracket)
          items = []
          until current.type == :rbracket
            items << parse_or
            advance if current.type == :comma
          end
          expect(:rbracket)
          Model::ListExpression.new(items: items)
        end

        def parse_bracketed_predicate
          expect(:lbracket)
          predicate = parse_or
          expect(:rbracket)
          predicate
        end

        def callable_name(node)
          raise ParseError, 'only a named path can be called' unless node.is_a?(Model::PathExpression)

          steps = Array(node.steps)
          raise ParseError, 'a path with a predicate cannot be called' if steps.any? { |step| Array(step.predicates).any? }

          steps.map(&:name).join('.')
        end

        def append_step(node, name)
          raise ParseError, "cannot take the step #{name.inspect} of a non-path expression" unless node.is_a?(Model::PathExpression)

          Model::PathExpression.new(steps: Array(node.steps) + [Model::PathStep.new(name: name)])
        end

        def append_predicate(node, predicate)
          raise ParseError, 'a predicate attaches to a path step' unless node.is_a?(Model::PathExpression) && Array(node.steps).any?

          steps = Array(node.steps).dup
          last = steps.pop
          steps << Model::PathStep.new(name: last.name,
                                       predicates: Array(last.predicates) + [predicate])
          Model::PathExpression.new(steps: steps)
        end

        # ---- token helpers ----

        def current
          @tokens[@index]
        end

        def advance
          token = @tokens[@index]
          @index += 1
          token
        end

        def at_end?
          current.type == :eof
        end

        def keyword?(word)
          current.type == :keyword && current.value == word
        end

        def comparison_operator?
          current.type == :operator
        end

        def dot?
          current.type == :dot
        end

        def lparen?
          current.type == :lparen
        end

        def rparen?
          current.type == :rparen
        end

        def lbracket?
          current.type == :lbracket
        end

        def rbrace?
          current.type == :rbrace
        end

        def expect(type)
          token = current
          raise ParseError, "expected #{type} but found #{token.value.inspect} at position #{token.position}" unless token.type == type

          advance
        end

        def expect_ident
          token = current
          raise ParseError, "expected an identifier but found #{token.value.inspect} at position #{token.position}" unless token.type == :ident

          advance
          token.value
        end

        def expect_keyword(word)
          raise ParseError, "expected #{word.inspect}" unless keyword?(word)

          advance
        end

        # ---- lexer ----

        def tokenize(text)
          tokens = []
          position = 0
          while position < text.length
            character = text[position]
            if character.match?(/\s/)
              position += 1
            elsif character == '"'
              start = position
              value, position = read_string(text, position)
              tokens << Token.new(:string, value, start)
            elsif character.match?(/[0-9]/) ||
                  (character == '-' && text[position + 1].to_s.match?(/[0-9]/))
              token, position = read_integer(text, position)
              tokens << token
            elsif character.match?(IDENT_START)
              token, position = read_ident(text, position)
              tokens << token
            else
              token, position = read_symbol(text, position)
              tokens << token
            end
          end
          tokens << Token.new(:eof, nil, text.length)
          tokens
        end

        def read_string(text, position)
          start = position
          position += 1
          value = +''
          while position < text.length && text[position] != '"'
            if text[position] == '\\'
              position += 1
              value << unescape(text[position])
            else
              value << text[position]
            end
            position += 1
          end
          raise ParseError, "unterminated string at position #{start}" if position >= text.length

          [value, position + 1]
        end

        def unescape(character)
          case character
          when 'n' then "\n"
          when 't' then "\t"
          when 'r' then "\r"
          when nil then raise ParseError, 'unterminated string escape'
          else character
          end
        end

        def read_integer(text, position)
          start = position
          position += 1 if text[position] == '-'
          position += 1 while position < text.length && text[position].match?(/[0-9]/)
          [Token.new(:integer, text[start...position].to_i, start), position]
        end

        def read_ident(text, position)
          start = position
          position += 1 while position < text.length && text[position].match?(IDENT_CHAR)
          value = text[start...position]
          type = KEYWORDS.include?(value) ? :keyword : :ident
          [Token.new(type, value, start), position]
        end

        def read_symbol(text, position)
          two = text[position, 2]
          return [Token.new(:operator, two, position), position + 2] if OPERATORS.include?(two)

          token = single_symbol(text[position], position)
          [token, position + 1]
        end

        def single_symbol(character, position)
          case character
          when '>' then Token.new(:operator, '>', position)
          when '<' then Token.new(:operator, '<', position)
          when '(' then Token.new(:lparen, character, position)
          when ')' then Token.new(:rparen, character, position)
          when '[' then Token.new(:lbracket, character, position)
          when ']' then Token.new(:rbracket, character, position)
          when '{' then Token.new(:lbrace, character, position)
          when '}' then Token.new(:rbrace, character, position)
          when ',' then Token.new(:comma, character, position)
          when '.' then Token.new(:dot, character, position)
          when ';' then Token.new(:semicolon, character, position)
          else raise ParseError, "unexpected character #{character.inspect} at position #{position}"
          end
        end
      end
    end
  end
end
