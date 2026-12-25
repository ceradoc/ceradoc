# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `iso-standard.normref.boilerplate(only: below)` and
      # `bibgroup.new(:normative) { … }` — a call into a module's API, with
      # an optional statement body. +close+ records whether the corpus
      # spelled the argument-list closer `)` or `}`.
      class MethodCall < Base
        attribute :path, :string
        attribute :arguments, Argument, collection: true
        attribute :close, :string
        attribute :body, Base, collection: true, polymorphic_class: true

        # The module the call resolves into (`iso-standard` of
        # `iso-standard.normref.boilerplate`).
        def receiver
          segments = path.to_s.split('.')
          segments.size > 1 ? segments.first : nil
        end

        # The method name — the last path segment.
        def method
          path.to_s.split('.').last
        end
      end
    end
  end
end
