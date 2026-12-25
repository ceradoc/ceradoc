# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # Bidirectional typed transformers between the Selagraph format model and
    # {CoreModel}: two transformers, the whole cost of the spoke.
    module Transform
      autoload :ToCoreModel, "#{__dir__}/transform/to_core_model"
      autoload :FromCoreModel, "#{__dir__}/transform/from_core_model"
      autoload :Correspondence, "#{__dir__}/transform/correspondence"
      autoload :InlineTransform, "#{__dir__}/transform/inline_transform"
    end
  end
end
