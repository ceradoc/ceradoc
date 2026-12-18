# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Serializer
      module Serializers
        module Inline
          # The generic strategy for adoc_wrap-declared models (#388):
          # serialize the content, escape the declared characters, drop
          # empties, and double the delimiters when the element is
          # unconstrained.
          class Wrap < Base
            class << self
              # Registration hook used by Model::AdocWrap's declaration:
              # the model carries the mapping (adoc_wrap_spec), this
              # class only renders it.
              def register_model(model_class, _spec)
                ElementRegistry.register(model_class, self)
              end
            end

            def to_adoc(model, _options = {})
              spec = model.class.adoc_wrap_spec
              content = serialize_content(model.public_send(spec[:field] || :content))
              content = Ceradoc::Util::AsciiDoc.escape_characters(content, escape_chars: spec[:escape]) if spec[:escape].any?

              return '' if content.empty?

              # Only wrap models declaring an unconstrained attribute
              # (Bold, Italic) double their delimiters; the attribute
              # existence is the type check (no duck-typing).
              doubled = spec[:unconstrained] &&
                        model.class.attributes.key?(:unconstrained) && model.unconstrained
              if doubled
                "#{spec[:unconstrained]}#{content}#{spec[:unconstrained]}"
              else
                "#{spec[:open]}#{content}#{spec[:close]}"
              end
            end
          end
        end
      end
    end
  end
end
