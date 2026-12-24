# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      # Declared adoc serialization for wrap-shaped inline elements
      # (SSOT stage 4, ceradoc#388): the model declares its delimiter
      # pair, the characters that need escaping inside it, and the
      # unconstrained doubling — the generic Wrap strategy renders it.
      #
      #   class Bold < Base
      #     include AdocWrap
      #     adoc_wrap '*', escape: '*', unconstrained: '**'
      #   end
      #
      # Elements with genuinely algorithmic unparsing (flanking rules,
      # span syntax) keep their per-element strategy classes; the
      # canonical fixed point of the roundtrip Checker guards every
      # migration step.
      module AdocWrap
        def self.included(base)
          base.extend(ClassMethods)
        end

        module ClassMethods
          # @param open [String] the constrained opening delimiter
          # @param close [String] the closing delimiter (default: open)
          # @param escape [Array<String>, nil] characters escaped inside
          # @param unconstrained [String, nil] the doubled form when the
          #   element is unconstrained
          # @param field [Symbol] the attribute the delimiters wrap
          #   (default: :content)
          def adoc_wrap(open, close: open, escape: nil, unconstrained: nil, field: nil)
            spec = { open: open, close: close,
                     escape: Array(escape).map { |item| item.is_a?(String) ? item.dup.freeze : item }.freeze,
                     unconstrained: unconstrained,
                     field: field }.freeze
            @adoc_wrap_spec = spec

            Serializer::Serializers::Inline::Wrap.register_model(self, spec)
            spec
          end

          def adoc_wrap_spec
            @adoc_wrap_spec
          end
        end
      end
    end
  end
end
