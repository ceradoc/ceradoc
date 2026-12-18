# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      module Inline
        class Passthrough < Base
          include AdocWrap

          # Declared mapping (SSOT stage 4, #388): the generic Wrap
          # strategy renders it; the per-element class retired. Wraps
          # the raw payload in triple-plus delimiters so downstream
          # consumers know to skip inline substitution.
          adoc_wrap '+++'

          attribute :content, :string
          attribute :form, :string, default: -> { 'triple' }
        end
      end
    end
  end
end
