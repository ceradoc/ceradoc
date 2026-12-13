# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      module Inline
        # Small text inline element for AsciiDoc documents.
        #
        # Small text is rendered with a size role: [.small]#text#.
        #
        # @!attribute [r] text
        #   @return [String] The text content to make smaller
        #
        # @example Create small text
        #   small = Ceradoc::AsciiDoc::Model::Inline::Small.new
        #   small.text = "Fine print"
        #   small.to_adoc # => "[.small]#Fine print#"
        #
        class Small < Base
          include AdocWrap

          # Declared mapping (SSOT stage 4, #388): the generic Wrap
          # strategy renders it; the per-element class retired.
          adoc_wrap '[.small]#', close: '#', field: :text

          attribute :text, :string
        end
      end
    end
  end
end
