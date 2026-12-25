# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # The AsciiDoc-inherited `:sectnums:` document attribute.
      class DocumentAttribute < Base
        attribute :key, :string
        attribute :value, :string
      end
    end
  end
end
