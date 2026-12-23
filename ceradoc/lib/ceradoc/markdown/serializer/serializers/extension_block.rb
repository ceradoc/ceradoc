# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class ExtensionBlock < ElementSerializer
          handles_type ::Ceradoc::Markdown::ExtensionBlock

          def call(element, _ctx)
            content = element.content.to_s
            newline = content.empty? || content.end_with?("\n") ? '' : "\n"
            "::: #{element.name}#{attribute_list_to_s(element)}\n#{content}#{newline}:::"
          end

          private

          def attribute_list_to_s(element)
            parts = []
            parts << "##{element.id}" if element.id && !element.id.to_s.empty?
            Array(element.classes).each { |cls| parts << ".#{cls}" }
            Array(element.attributes).each { |nv| parts << %(#{nv.name}="#{nv.value}") }
            parts.empty? ? '' : "{#{parts.join(' ')}}"
          end
        end
      end
    end
  end
end
