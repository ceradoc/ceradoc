# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # A Selagraph attribute line: `key: value`. Under a heading it is that
      # section's attribute block — `type: iso-standard.section.scope` is the
      # semantic type carried as data, which is the whole point of the
      # syntax.
      class Attribute < Base
        attribute :key, :string
        attribute :value, :string
      end
    end
  end
end
