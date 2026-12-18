# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      # Single source of truth for AsciiDoc Model::AttributeList ->
      # CoreModel::Metadata conversion (DRY/MECE).
      #
      # Promotes the first positional attribute to `style` and the
      # `role=` named attribute to `role`, matching the AsciiDoc
      # block-header semantics that downstream consumers (ceradoc-mirror)
      # dispatch on to pick a JS section type (annex, abstract, ...).
      #
      # Returns nil for anything that isn't a typed AttributeList so
      # callers can pass through optional/missing inputs without an
      # extra guard.
      module AttributeListToMetadata
        module_function

        # Legacy language-tag spellings accepted on input (i18n M1a,
        # #391): canonical code internally.
        LANG_ALIASES = { 'jp' => 'ja' }.freeze

        def call(list)
          return nil unless list.is_a?(Ceradoc::AsciiDoc::Model::AttributeList)

          metadata = Ceradoc::CoreModel::Metadata.new
          first_positional = list.positional.first
          metadata['style'] = first_positional.value if first_positional
          # Every named attribute rides the metadata (in source order) so
          # the block-header attribute list can be reconstructed on the
          # way back: `heading=Scope`, `role=...`, and friends.
          list.named.each do |named|
            metadata[named.name] = named.value.first.to_s if named.value&.any?
          end
          metadata
        end

        # The section-level `lang=` named attribute: nil when the list
        # carries none (the attribute stays off the wire).
        def lang_from(list)
          return nil unless list.is_a?(Ceradoc::AsciiDoc::Model::AttributeList)

          named_lang = list.named.find { |n| n.name == 'lang' }
          return nil unless named_lang&.value&.any?

          raw = named_lang.value.first.to_s
          LANG_ALIASES.fetch(raw, raw)
        end
      end
    end
  end
end
