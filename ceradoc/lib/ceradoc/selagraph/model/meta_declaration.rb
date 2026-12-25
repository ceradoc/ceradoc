# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `meta identifier { docnumber: string, edition: integer }` — a declared
      # metadata vocabulary group: field name and primitive type.
      class MetaDeclaration < Base
        attribute :name, :string
        attribute :fields, MetaField, collection: true
      end
    end
  end
end
