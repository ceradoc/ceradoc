# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      module Inline
        # Underline inline text formatting for AsciiDoc documents.
        #
        # Underlined text is rendered with underscores: [u]#text#.
        #
        # @!attribute [r] text
        #   @return [String] The text content to underline
        #
        # @example Create underlined text
        #   underline = Ceradoc::AsciiDoc::Model::Inline::Underline.new
        #   underline.text = "Underlined"
        #   underline.to_adoc # => "[u]#Underlined#"
        #
        class Underline < Base
          include AdocWrap

          # Declared mapping (SSOT stage 4, #388): the generic Wrap
          # strategy renders it; the per-element class retired.
          adoc_wrap '[.underline]#', close: '#', field: :text

          attribute :text, :string
        end
      end
    end
  end
end
