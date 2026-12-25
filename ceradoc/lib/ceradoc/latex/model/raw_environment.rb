# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # An environment Ceradoc does not interpret. Its body is carried
      # verbatim so nothing the author wrote is dropped.
      class RawEnvironment < Block
        attribute :name, :string
        attribute :content, :string
      end
    end
  end
end
