# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `use iso-standard` — the document declares a semantic vocabulary it
      # consumes. This is Selagraph's module import: an explicit, named
      # dependency rather than a hardcoded dialect.
      class ModuleImport < Base
        attribute :name, :string
      end
    end
  end
end
