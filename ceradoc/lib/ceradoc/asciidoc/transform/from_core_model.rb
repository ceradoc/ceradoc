# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      # Native-first adapter for CoreModel -> AsciiDoc format model (#543).
      # The Ruby transform implementation lives in the Rust engine.
      class FromCoreModel
        class << self
          def transform(core_model)
            return core_model.map { |item| transform(item) } if core_model.is_a?(Array)

            # Pinned-engine degradations — delete with EngineDegradation.
            Native.adoc_from_core_model(
              TableCellEscaping.apply(EngineDegradation.apply(core_model))
            )
          end
        end
      end
    end
  end
end
