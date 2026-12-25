# frozen_string_literal: true

module Ceradoc
  module Rst
    # The two transformers a spoke costs. Dispatch is typed both ways — by
    # model CLASS, never by a semantic-type string.
    module Transform
      autoload :ToCoreModel, "#{__dir__}/transform/to_core_model"
      autoload :FromCoreModel, "#{__dir__}/transform/from_core_model"
    end
  end
end
