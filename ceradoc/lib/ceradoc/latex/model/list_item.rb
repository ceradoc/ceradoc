# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # One `\item` of a list environment. `label` carries the optional
      # argument (`\item[Term]`, the `description` list's term).
      class ListItem < BlockContainer
        attribute :label, :string
      end
    end
  end
end
