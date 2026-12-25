# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # One parameter of a declared function: `name: type`, where the type of
      # an enumeration is spelled `a|b`.
      class FunctionParameter < Base
        attribute :name, :string
        attribute :type, :string

        # The allowed values of an enumerated parameter, or nil when the
        # parameter names a primitive type.
        def allowed_values
          return nil unless type.to_s.include?('|')

          type.to_s.split('|').map(&:strip)
        end
      end
    end
  end
end
