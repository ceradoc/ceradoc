# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `this.secnum = nil` — an assignment into the document's namespace.
      class Assignment < Base
        attribute :name, :string
        attribute :expression, :string
      end
    end
  end
end
