# frozen_string_literal: true

module Ceradoc
  module NativeMarkup
    module Profiles
      # CJK fullwidth punctuation profile for keyboards where native
      # punctuation replaces ASCII markup control characters.
      class Cjk < Profile
        NATIVE_SPACE = '　'

        DELIMITER_CHARS = {
          '＝' => '=', '－' => '-', 'ー' => '-',
          '―' => '-', '—' => '-', '−' => '-',
          '＿' => '_', '＊' => '*', '．' => '.',
          '＋' => '+', '／' => '/', '～' => '~',
          '｀' => '`', '｜' => '|'
        }.freeze
        DELIMITER_ALPHABET = %w[= - _ * . + / ~ `].freeze
        BRACKET_ALIASES = {
          '〚' => '[', '〛' => ']',
          '［' => '[', '］' => ']',
          '｛' => '{', '｝' => '}'
        }.freeze
        PAIRED_MARKERS = {
          '｀' => '`', '＊' => '*', '＿' => '_'
        }.freeze
        LIST_MARKER_MAP = {
          '*' => '*', '＊' => '*', '·' => '*', '・' => '*',
          '•' => '*', '-' => '-', '－' => '-', 'ー' => '-',
          '—' => '-', '+' => '+', '＋' => '+',
          '.' => '.', '．' => '.', '。' => '.'
        }.freeze
        FENCE_CHARS = {
          '｀' => '`', '～' => '~'
        }.freeze
        CAPTION_MARKERS = ['。', '．'].freeze

        ATTRIBUTE_REPLACEMENTS = begin
          map = {}
          (0xFF01..0xFF5E).each do |codepoint|
            map[codepoint.chr(Encoding::UTF_8).freeze] = (codepoint - 0xFEE0).chr(Encoding::UTF_8).freeze
          end
          {
            NATIVE_SPACE => ' ', '、' => ',',
            '‘' => "'", '’' => "'", '“' => '"', '”' => '"'
          }.each { |native, ascii| map[native] = ascii }
          map.freeze
        end

        DIGIT_MAP = (0xFF10..0xFF19).to_h do |codepoint|
          [codepoint.chr(Encoding::UTF_8).freeze, (codepoint - 0xFF10).to_s.freeze]
        end.freeze

        def native_space = NATIVE_SPACE
        def delimiter_chars = DELIMITER_CHARS
        def delimiter_alphabet = DELIMITER_ALPHABET
        def bracket_aliases = BRACKET_ALIASES
        def paired_markers = PAIRED_MARKERS
        def attribute_replacements = ATTRIBUTE_REPLACEMENTS
        def list_marker_map = LIST_MARKER_MAP
        def fence_chars = FENCE_CHARS
        def caption_markers = CAPTION_MARKERS
        def digit_map = DIGIT_MAP
      end
    end
  end
end
