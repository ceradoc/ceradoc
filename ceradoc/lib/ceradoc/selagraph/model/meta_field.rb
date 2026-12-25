# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # One field of a declared metadata group: `docnumber: string`.
      class MetaField < Base
        attribute :name, :string
        attribute :type, :string
      end
    end
  end
end
