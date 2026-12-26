# frozen_string_literal: true

module Ceradoc
  # The shared `cite:[...]` citation spelling used by the AsciiDoc and
  # Markdown lanes: keys plus the optional `locator`, `prefix` and `suffix`
  # attributes in an attribute-list bracket.
  module CitationSyntax
    module_function

    def format(keys, locator = nil, prefix = nil, suffix = nil)
      items = Array(keys).filter_map do |key|
        text = key.to_s
        quote_if_needed(text) unless text.empty?
      end
      [['locator', locator], ['prefix', prefix], ['suffix', suffix]].each do |name, value|
        text = value.to_s
        items << "#{name}=#{quote_if_needed(text)}" unless text.empty?
      end
      "cite:[#{items.join(',')}]"
    end

    def quote_if_needed(text)
      needs_quotes = text != text.strip || text.match?(/[,="\\]/)
      return text unless needs_quotes

      "\"#{text.gsub('\\', '\\\\\\\\').gsub('"', '\\"')}\""
    end
  end
end
