# frozen_string_literal: true

module Ceradoc
  module Latex
    # Bidirectional typed transformers between the LaTeX format model and
    # {CoreModel}: two transformers, the whole cost of the spoke.
    module Transform
      autoload :ToCoreModel, "#{__dir__}/transform/to_core_model"
      autoload :FromCoreModel, "#{__dir__}/transform/from_core_model"
      autoload :Correspondence, "#{__dir__}/transform/correspondence"
    end
  end
end
