# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Include < ElementSerializer
          handles_type ::Ceradoc::Markdown::Include

          def call(element, _ctx)
            "include::#{element.target}[#{element.raw_options}]"
          end
        end
      end
    end
  end
end
