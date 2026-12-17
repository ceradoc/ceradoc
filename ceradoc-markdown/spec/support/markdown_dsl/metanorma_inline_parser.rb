# frozen_string_literal: true

module Ceradoc
  module Markdown
    module SpecSupport
      # Opt-in semantic inline grammar reference (DSL parity).
      class MetanormaInlineParser < InlineParser
        rule(:semantic_label) { (str(']').absent? >> any).repeat }
        rule(:semantic_destination) { (match['\\s()'].absent? >> any).repeat(1) }
        rule(:semantic_image) do
          str('![').ignore >> semantic_label.as(:semantic_alt) >> str('](').ignore >>
            semantic_destination.as(:semantic_src) >> str(')').ignore
        end
        rule(:semantic_link) do
          str('[').ignore >> semantic_label.as(:semantic_label) >> str('](').ignore >>
            semantic_destination.as(:semantic_target) >> str(')').ignore
        end
        rule(:element) { semantic_image | semantic_link | code_span | checked_delimiter_run }
      end
    end
  end
end
