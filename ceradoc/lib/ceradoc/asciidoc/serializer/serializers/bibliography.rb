# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Serializer
      module Serializers
        class Bibliography < Base
          def to_adoc(model, _options = {})
            @model = model
            adoc = +''
            adoc << "#{gen_anchor}\n" unless gen_anchor.empty?
            adoc << "[bibliography]\n"
            adoc << "== #{model.title}\n\n"
            model.entries&.each do |entry|
              serialized = entry.to_adoc.to_s
              adoc << serialized
              adoc << "\n" unless serialized.end_with?("\n")
            end
            adoc
          end

          private

          attr_reader :model

          def gen_anchor
            return '' unless @model.anchor

            @model.anchor.to_adoc
          end
        end
      end

      # Self-register this serializer
      ElementRegistry.register(Ceradoc::AsciiDoc::Model::Bibliography, Serializers::Bibliography)
    end
  end
end
