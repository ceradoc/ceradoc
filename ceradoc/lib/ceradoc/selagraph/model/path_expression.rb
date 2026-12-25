# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `a.b.c`, `this.path`, `sections[type ~= "*.clause"]` — a path: an
      # ordered run of steps, each optionally carrying predicates that
      # filter the value the step produced.
      class PathExpression < Expression
        attribute :steps, PathStep, collection: true

        def root_name
          Array(steps).first&.name
        end
      end
    end
  end
end
