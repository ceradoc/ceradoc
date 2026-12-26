# frozen_string_literal: true

module Ceradoc
  module Rst
    # The two transformers a spoke costs. Dispatch is typed both ways — by
    # model CLASS, never by a semantic-type string — and the class->hook
    # pairs are declared in `grammar/ceradoc-rst.correspondences.yml`
    # (see {Correspondence}).
    module Transform
      autoload :ToCoreModel, "#{__dir__}/transform/to_core_model"
      autoload :FromCoreModel, "#{__dir__}/transform/from_core_model"
      autoload :Correspondence, "#{__dir__}/transform/correspondence"
    end
  end
end
