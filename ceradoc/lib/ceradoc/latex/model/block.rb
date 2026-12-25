# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # Block-level LaTeX element. Abstract: every concrete block inherits
      # from it so heterogeneous block collections (Document#blocks,
      # ListItem#blocks, …) are typed `Block` and dispatch on the class.
      class Block < Base; end
    end
  end
end
