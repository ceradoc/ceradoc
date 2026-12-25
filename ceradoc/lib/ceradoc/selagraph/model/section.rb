# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `~~ Scope` — a section. The level is the number of leading tildes.
      # +attributes+ carries the section's attribute block, whose `type:`
      # entry is the namespaced semantic type — data, not a parser branch.
      class Section < Base
        attribute :level, :integer
        attribute :title_inlines, Base, collection: true, polymorphic_class: true
        attribute :attributes, Attribute, collection: true
        attribute :blocks, Base, collection: true, polymorphic_class: true

        # The declared semantic type (`iso-standard.section.scope`), or nil
        # for an untyped section.
        def semantic_type
          found = Array(attributes).find { |attribute| attribute.key == 'type' }
          found&.value
        end

        # The `title:` attribute, when the heading line itself was bare.
        def declared_title
          found = Array(attributes).find { |attribute| attribute.key == 'title' }
          found&.value
        end
      end
    end
  end
end
