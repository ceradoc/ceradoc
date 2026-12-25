# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `review(name: ISO, date: 20170101, from: this.foreword) { … }` — a
      # first-class review annotation: typed arguments plus an annotated
      # body. Selagraph's flagship construct: the annotation is a node in the
      # document, not a comment stuck to a side channel.
      class ReviewAnnotation < Base
        attribute :arguments, Argument, collection: true
        attribute :body, Base, collection: true, polymorphic_class: true

        def argument_value(name)
          arg = Array(arguments).find { |candidate| candidate.name == name }
          arg&.value
        end
      end
    end
  end
end
