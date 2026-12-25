# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `~~ Scope` — a section. The level is the number of leading tildes.
      # +attributes+ carries the section's attribute block, whose `type:`
      # entry is the namespaced semantic type — data, not a parser branch.
      # A section's attribute block is its declaration list, so `lang:`,
      # `script:` and `tag:` are read from it exactly as `type:` is.
      class Section < Base
        attribute :level, :integer
        attribute :title_inlines, Base, collection: true, polymorphic_class: true
        attribute :attributes, Attribute, collection: true
        attribute :blocks, Base, collection: true, polymorphic_class: true

        # The value of the declaration +name+: the section's attribute block
        # is its declaration list, so that is read first; a declaration list
        # on the lines before the heading is read second.
        def declaration(name)
          found = Array(attributes).find { |attribute| attribute.key == name }
          found&.value || super
        end

        # The `title:` attribute, when the heading line itself was bare.
        def declared_title
          declaration('title')
        end
      end
    end
  end
end
