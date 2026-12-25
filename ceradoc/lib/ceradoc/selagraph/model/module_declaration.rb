# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `module iso-standard { … }` — a vocabulary authored in Selagraph
      # itself: its semantic types, its metadata vocabulary and its function
      # signatures. A document declares the module it imports and the module
      # is the schema; no file outside the language is needed.
      class ModuleDeclaration < Base
        attribute :name, :string
        attribute :types, TypeDeclaration, collection: true
        attribute :metas, MetaDeclaration, collection: true
        attribute :functions, FunctionDeclaration, collection: true
      end
    end
  end
end
