# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      module Inline
        # Monospace inline text formatting for AsciiDoc documents.
        #
        # Monospace text is rendered with backticks: `monospace text`.
        # Used for code, commands, and technical terms.
        #
        # @!attribute [r] content
        #   @return [String, Array<Lutaml::Model::Serializable>] The text content to format as monospace
        #
        # @!attribute [r] unconstrained
        #   @return [Boolean] Whether to use unconstrained formatting (default: true)
        #
        # @example Create monospace text
        #   mono = Ceradoc::AsciiDoc::Model::Inline::Monospace.new
        #   mono.content = "code"
        #   mono.to_adoc # => "`code`"
        #
        # @see Ceradoc::AsciiDoc::Model::Inline::Bold Bold text
        # @see Ceradoc::AsciiDoc::Model::Inline::Italic Italic text
        #
        class Monospace < Base
          include AdocWrap

          # Declared mapping (SSOT stage 4, #388): the generic Wrap
          # strategy renders it; the per-element class retired.
          adoc_wrap '`', escape: '`', unconstrained: '``'

          attribute :content,
                    Lutaml::Model::Serializable,
                    default: -> {},
                    polymorphic: [
                      Lutaml::Model::Type::String,
                      :array
                    ]
          attribute :unconstrained, :boolean, default: -> { true }
        end
      end
    end
  end
end
