# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # A term entry. Written either through the term constructor
      # (`iso-standard.term(term = paddy, alt = […], definition = …)`) or as
      # a `~~~` heading with `def:`/`alt:`/`domain:`/`source:`/`r:` field
      # lines inside a section typed `*.terms_and_defs`.
      #
      # +fields+ (inherited from {Base}) is every field line of the term in
      # source order; +body+ is the term's content — its free-text
      # definition, notes and examples.
      class Term < Base
        attribute :module_name, :string
        attribute :anchor, :string
        attribute :text, :string
        attribute :alternatives, :string, collection: true
        attribute :deprecated, :string
        attribute :domain, :string
        attribute :definition, :string
        attribute :example, :string
        attribute :language, :string
        attribute :source, :string
        attribute :body, Base, collection: true, polymorphic_class: true
      end
    end
  end
end
