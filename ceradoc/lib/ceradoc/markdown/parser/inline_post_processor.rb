# frozen_string_literal: true

module Ceradoc
  module Markdown
    module Parser
      # AST-phase inline post-processing for the PARG inline entry:
      # entity/code capture decoding ({dec_entity: "65"} -> "A",
      # {code_raw: s} -> {code: process_code(s)}) and CommonMark
      # delimiter-stack emphasis resolution.
      module InlinePostProcessor
        module_function

        def process(tree)
          process_emphasis(normalize_dynamic_captures(tree))
        end

        def unicode_codepoint(base, string)
          i = string.to_s.to_i(base)
          return "\uFFFD" if i.zero?

          i.chr(Encoding::UTF_8)
        rescue RangeError
          "\uFFFD"
        end

        def unicode_dec(string)
          unicode_codepoint(10, string)
        end

        def unicode_hex(string)
          unicode_codepoint(16, string)
        end

        def lookup_entity(string)
          HTML_ENTITIES[string.to_s] || "&#{string};"
        end

        def process_code(string)
          string = string.to_s
          string.tr!("\n", ' ')
          return string.slice(1, string.length - 2) if string.length > 2 && string.start_with?(' ') && string.end_with?(' ')

          string
        end

        def can_open_emphasis(elem)
          return false unless elem[:left_flanking]
          return true unless elem[:char] == '_'

          !elem[:right_flanking] || (elem[:right_flanking] && elem[:preceded_by_punc])
        end

        def can_close_emphasis(elem)
          return false unless elem[:right_flanking]
          return true unless elem[:char] == '_'

          !elem[:left_flanking] || (elem[:left_flanking] && elem[:followed_by_punc])
        end

        def rule_of_three(opener, closer)
          return true unless (can_open_emphasis(opener) && can_close_emphasis(opener)) ||
                             (can_open_emphasis(closer) && can_close_emphasis(closer))

          ((opener[:length] % 3).zero? && (closer[:length] % 3).zero?) ||
            (opener[:length] + closer[:length]) % 3 != 0
        end

        def used_delims_to_text(elems)
          elems.map do |elem|
            if elem.key?(:char)
              next if elem[:length] < 1

              { text: elem[:char] * elem[:length] }
            else
              elem
            end
          end.compact
        end

        def build_delim_stack(tree)
          delim_stack = []
          tree.each_with_index do |elem, idx|
            next unless elem.is_a?(Hash) || elem.length != 1

            key = elem.first.first
            if %i[rsp rpp rfp].include?(key)
              outer_key = key
              tree[idx] = elem = elem[key]
              key = elem.first.first
            end
            next unless %i[bfdr lfdr rfdr nfdr].include?(key)

            delim_stack << idx
            elem[:char] = elem[key].to_s[0]
            elem[:length] = elem[key].length
            elem[:left_flanking] = %i[bfdr lfdr].include?(key)
            elem[:right_flanking] = %i[bfdr rfdr].include?(key)
            elem[:preceded_by_punc] = %i[rsp rpp].include?(outer_key)
            elem[:followed_by_punc] = %i[rsp rfp].include?(outer_key)
          end
          delim_stack
        end

        def process_emphasis(tree)
          delim_stack = build_delim_stack(tree)
          cur_pos = 0
          openers_bottom = { '*' => 0, '_' => 0 }
          while (closer_offset = delim_stack[cur_pos..].index { |i| can_close_emphasis(tree[i]) })
            cur_pos += closer_offset
            closer = tree[closer_idx = delim_stack[cur_pos]]
            opener_bottom = openers_bottom[closer[:char]]
            opener_to_cur = delim_stack.slice(opener_bottom, cur_pos - opener_bottom)
            opener_offset = (opener_to_cur || []).rindex do |i|
              can_open_emphasis(tree[i]) && tree[i][:char] == closer[:char] && rule_of_three(tree[i], closer)
            end
            if opener_offset
              opener = tree[opener_idx = delim_stack[opener_bottom + opener_offset]]
              strong = opener[:length] > 1 && closer[:length] > 1
              contents_range = (opener_idx + 1)..(closer_idx - 1)
              contents = used_delims_to_text(tree.slice!(contents_range))
              tree.insert(opener_idx + 1, { (strong ? :strong : :emph) => contents })
              middle = (opener_bottom + opener_offset + 1)..(cur_pos - 1)
              delim_stack.slice!(middle)
              delim_stack.map! { |i| i <= opener_idx ? i : (i - contents_range.size + 1) }
              cur_pos -= middle.size
              if (opener[:length] -= strong ? 2 : 1).zero?
                delim_stack.slice!(opener_bottom + opener_offset)
                cur_pos -= 1
              end
              delim_stack.slice!(cur_pos) if (closer[:length] -= strong ? 2 : 1).zero?
            else
              openers_bottom[closer[:chr]] = cur_pos - 1
              if can_open_emphasis(closer)
                cur_pos += 1
              else
                delim_stack.slice!(cur_pos)
              end
            end
          end
          used_delims_to_text(tree)
        end

        def normalize_dynamic_captures(node)
          case node
          when Array
            node.map { |child| normalize_dynamic_captures(child) }
          when Hash
            if node.size == 1
              case node.keys.first
              when :dec_entity then return unicode_dec(node.values.first)
              when :hex_entity then return unicode_hex(node.values.first)
              when :entity_name then return lookup_entity(node.values.first)
              when :code_raw then return { code: process_code(node.values.first.to_s) }
              end
            end
            node.transform_values { |v| normalize_dynamic_captures(v) }
          else
            node
          end
        end
      end
    end
  end
end
