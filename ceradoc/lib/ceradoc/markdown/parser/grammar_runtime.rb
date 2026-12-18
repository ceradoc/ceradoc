# frozen_string_literal: true

require 'parsanol'

module Ceradoc
  module Markdown
    module Parser
      # Ruby-tier custom atoms for ceradoc-markdown.parg: the parts of
      # the block grammar that need runtime state or Parslet result
      # shaping, which PARG expresses only as host-registered atoms.
      #
      # Each atom reproduces the matching DSL construct in
      # block_parser.rb exactly; grammar_parity_spec holds them to it.

      # Base for custom atoms. They read captures, so no result that
      # contains one may be memoized (same contract as Atoms::Dynamic).
      class GrammarAtom < Parsanol::Atoms::Custom
        def cached?
          false
        end

        def try(source, context, consume_all)
          context.mark_cache_unsafe!
          super
        end

        private

        def rule(name)
          Grammar.atom(name)
        end
      end

      # `X.ignore`: matches the named rule, yields nothing.
      module Ign
        class Base < GrammarAtom
          def try_match(source, context, _consume_all)
            ok, = rule(self.class::RULE).apply(source, context, false)
            ok ? [true, nil] : [false, nil]
          end
        end

        class LineEnding < Base; RULE = 'line_ending_raw'; end
        class BlankLine < Base; RULE = 'blank_line_raw'; end
        class WhitespaceRepeat < Base; RULE = 'whitespace_repeat'; end
        class ThematicChars < Base; RULE = 'thematic_break_chars'; end
        class ThematicInList < Base; RULE = 'thematic_break_in_list'; end
        class BlankLineVerbatim < Base; RULE = 'blank_line_verbatim'; end
      end

      # `.output(value)` fixed yields (Atoms::Constant in the DSL).
      module Const
        class Base < GrammarAtom
          def try_match(_source, _context, _consume_all)
            [true, self.class::VALUE]
          end
        end

        class Hr < Base; VALUE = { hr: true }.freeze; end
        class LnEmpty < Base; VALUE = { ln: '' }.freeze; end
        class Empty < Base; VALUE = ''; end
      end

      # Block nesting: the `scope`/`continuation`/`open_block` trio and
      # the fence-aware dynamic rules of the DSL grammar.
      module Nesting
        # Matches the innermost enclosing block's continuation (the
        # chain built by the scopes below), or "more input" at the top.
        class Continuation < GrammarAtom
          def try_match(source, context, _consume_all)
            captures = context.captures
            atom = captures.key?(:cont) ? captures[:cont] : rule('any_char_present')
            ok, = atom.apply(source, context, false)
            ok ? [true, nil] : [false, nil]
          end
        end

        # `scope { open_block(kind, cont) >> body }`: chains the new
        # block's continuation onto the enclosing one, then parses the
        # body rule inside the scope.
        class Scoped < GrammarAtom
          def try_match(source, context, _consume_all)
            context.scope do
              captures = context.captures
              own = continuation_atom
              captures[:cont] = captures.key?(:cont) ? captures[:cont] >> own : own
              captures[:block] = self.class::KIND
              ok, result = rule(self.class::BODY).apply(source, context, false)
              return ok ? [true, result] : [false, nil]
            end
          end
        end

        # `block_quote_cont`: a quote marker, or — only inside a
        # paragraph — a lazily continued line.
        class BlockQuoteContinuation < GrammarAtom
          def try_match(source, context, _consume_all)
            ok, result = rule('block_quote_marker').apply(source, context, false)
            return [true, result] if ok
            return [false, nil] unless context.captures[:block] == :paragraph

            rule('lazy_continuation').apply(source, context, false)
          end
        end

        class BlockQuoteScope < Scoped
          KIND = :block_quote
          BODY = 'block_quote_body'

          private

          def continuation_atom
            @continuation_atom ||= BlockQuoteContinuation.new
          end
        end

        class ParagraphScope < Scoped
          KIND = :paragraph
          BODY = 'paragraph_body'

          private

          def continuation_atom
            rule('paragraph_cont')
          end
        end

        # `code_fence_info`: backtick fences forbid backticks in the
        # info string.
        class FenceInfo < GrammarAtom
          def try_match(source, context, _consume_all)
            name = context.captures[:fence].to_s.chr == '`' ? 'fence_info_backtick' : 'fence_info_tilde'
            rule(name).apply(source, context, false)
          end
        end

        # `code_fence_close` body: the opening fence, then any run of
        # the fence character; yields nothing.
        class FenceClose < GrammarAtom
          def try_match(source, context, _consume_all)
            fence = context.captures[:fence].to_s
            atom = Parsanol::Atoms::Str.new(fence) >>
                   Parsanol::Atoms::Repetition.new(Parsanol::Atoms::Str.new(fence.chr), 0, nil, :repetition)
            ok, = atom.apply(source, context, false)
            ok ? [true, nil] : [false, nil]
          end
        end

        # Strips up to the fence's own indentation from content lines.
        class ConsumeFencedIndent < GrammarAtom
          def try_match(source, context, _consume_all)
            indent = context.captures[:fence_indent].to_s.length
            atom = if indent.positive?
                     Parsanol::Atoms::Repetition.new(Parsanol::Atoms::Str.new(' '), 0, indent, :repetition)
                   else
                     rule('any_char_present')
                   end
            atom.apply(source, context, false)
          end
        end
      end

      # Inline grammar atoms: CommonMark flanking lookbehinds, Unicode
      # character classes, and the context-sensitive backtick code span.
      module Inline
        class RegexChar < GrammarAtom
          def try_match(source, context, _consume_all)
            ok, value = self.class::ATOM.apply(source, context, false)
            ok ? [true, value] : [false, nil]
          end
        end

        class IgnoreLiteral < GrammarAtom
          def try_match(source, context, _consume_all)
            ok, = self.class::ATOM.apply(source, context, false)
            ok ? [true, nil] : [false, nil]
          end
        end

        class IgnBackslash < IgnoreLiteral
          ATOM = Parsanol::Atoms::Str.new('\\')
        end

        class IgnAmpHash < IgnoreLiteral
          ATOM = Parsanol::Atoms::Str.new('&#')
        end

        class IgnAmp < IgnoreLiteral
          ATOM = Parsanol::Atoms::Str.new('&')
        end

        class IgnSemi < IgnoreLiteral
          ATOM = Parsanol::Atoms::Str.new(';')
        end

        class IgnX < IgnoreLiteral
          ATOM = Parsanol::Atoms::Re.new('[xX]')
        end

        class UnicodeWSChar < RegexChar
          ATOM = Parsanol::Atoms::Re.new('[\\p{Zs}\\t\\r\\n\\f]')
        end

        class UnicodePunctChar < RegexChar
          ATOM = Parsanol::Atoms::Re.new('[\\p{P}\\p{S}]')
        end

        class LookbehindAtom < GrammarAtom
          def try_match(source, context, _consume_all)
            ok, = self.class::ATOM.apply(source, context, false)
            ok ? [true, nil] : [false, nil]
          end
        end

        class LBAny < LookbehindAtom
          ATOM = Parsanol::Atoms::Lookbehind.regex('[\\s\\S]')
        end

        class LBAnyNeg < LookbehindAtom
          ATOM = Parsanol::Atoms::Lookbehind.regex('[\\s\\S]', positive: false)
        end

        class LBUnicodeWS < LookbehindAtom
          ATOM = Parsanol::Atoms::Lookbehind.regex('[\\p{Zs}\\t\\r\\n\\f]')
        end

        class LBUnicodeWSNeg < LookbehindAtom
          ATOM = Parsanol::Atoms::Lookbehind.regex('[\\p{Zs}\\t\\r\\n\\f]', positive: false)
        end

        class LBUnicodePunct < LookbehindAtom
          ATOM = Parsanol::Atoms::Lookbehind.regex('[\\p{P}\\p{S}]')
        end

        class LBUnicodePunctNeg < LookbehindAtom
          ATOM = Parsanol::Atoms::Lookbehind.regex('[\\p{P}\\p{S}]', positive: false)
        end

        class LBUnicodeWSPunct < LookbehindAtom
          ATOM = Parsanol::Atoms::Lookbehind.regex('[\\p{Zs}\\t\\r\\n\\f\\p{P}\\p{S}]')
        end

        # NUL byte → replacement character (the DSL rule's `.output`).
        class NulByte < GrammarAtom
          ATOM = Parsanol::Atoms::Str.new("\0")

          def try_match(source, context, _consume_all)
            ok, = ATOM.apply(source, context, false)
            ok ? [true, "\uFFFD"] : [false, nil]
          end
        end

        # Backtick code span: opener length captured, matching closer
        # built from the captured run, content captured as code_raw.
        class CodeSpan < GrammarAtom
          def try_match(source, context, consume_all)
            code_span_atom.apply(source, context, consume_all)
          end

          private

          def code_span_atom
            @code_span_atom ||= begin
              open_guard = Parsanol::Atoms::Lookbehind.new(1, '`', positive: false)
              opener = Parsanol::Atoms::Str.new('`').repeat(1).capture(:code_opener).ignore
              dynamic = Parsanol::Atoms::Dynamic.new(proc do |_src, ctx|
                closer = Parsanol::Atoms::Lookbehind.new(1, '`', positive: false) >>
                         Parsanol::Atoms::Str.new(ctx.captures[:code_opener].to_s).ignore >>
                         Parsanol::Atoms::Str.new('`').absent?
                any = Parsanol::Atoms::Re.new('.')
                content = (closer.absent? >> any).repeat(1).as(:code_raw)
                content >> closer
              end)
              open_guard >> opener >> dynamic
            end
          end
        end
      end
    end
  end
end
