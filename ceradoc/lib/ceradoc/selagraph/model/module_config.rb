# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `iso-standard { section.refsig: Clause }` — in-document configuration
      # of a semantic module. `document { toc: }` is the same shape with the
      # implicit `document` module.
      class ModuleConfig < Base
        attribute :module_name, :string
        attribute :entries, ConfigEntry, collection: true
      end
    end
  end
end
