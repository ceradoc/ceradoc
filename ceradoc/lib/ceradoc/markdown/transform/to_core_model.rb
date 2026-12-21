# frozen_string_literal: true

module Ceradoc
  module Markdown
    module Transform
      # Native-first adapter for Markdown format model -> CoreModel (#543).
      class ToCoreModel
        class << self
          def transform(model)
            return model.map { |item| transform(item) } if model.is_a?(Array)
            return nil if model.is_a?(Ceradoc::Markdown::AttributeList)
            return model unless model.is_a?(Ceradoc::Markdown::Base)

            Native.md_to_core_model(model)
          end
        end
      end
    end
  end
end
