# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `type clause extends section { requires: title, allows: [paragraph, list] }`
      # — a declared semantic type: its parent type, the slots it requires,
      # the content it permits, and whether a title is optional, required or
      # disallowed (`title_mode`).
      class TypeDeclaration < Base
        attribute :name, :string
        attribute :extends, :string
        attribute :requires, :string, collection: true
        attribute :allows, :string, collection: true
        attribute :title_mode, :string

        # The type's name qualified by its declaring module
        # (`iso-standard.clause`), when the declaration is read in a module
        # scope.
        def qualified_name(module_name)
          [module_name, name].compact.join('.')
        end
      end
    end
  end
end
