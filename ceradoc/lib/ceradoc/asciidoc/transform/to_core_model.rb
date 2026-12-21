# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      # Native-first adapter for AsciiDoc format-model -> CoreModel (#543).
      # The Ruby transform implementation lives in the Rust engine.
      class ToCoreModel
        class << self
          def transform(model)
            return model.map { |item| transform(item) } if model.is_a?(Array)
            return model unless model.is_a?(Ceradoc::AsciiDoc::Model::Base)

            Native.adoc_to_core_model(model)
          end
        end
      end
    end
  end
end
