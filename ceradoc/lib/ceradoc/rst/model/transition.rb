# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A transition: a line of four or more repeated adornment characters
      # surrounded by blank lines.
      class Transition < Base
        attribute :adornment, :string

        key_value do
          map 'adornment', to: :adornment
        end
      end
    end
  end
end
