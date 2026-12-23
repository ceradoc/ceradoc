# frozen_string_literal: true

module Ceradoc
  module CoreModel
    # A structured cross-reference argument (e.g. `clause=3.1` in
    # `<<ISO7301,clause=3.1>>`). Ordered pair of name and value.
    class ReferenceArg < Base
      attribute :name, :string
      attribute :value, :string
    end
  end
end
