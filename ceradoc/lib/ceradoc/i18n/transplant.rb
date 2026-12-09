# frozen_string_literal: true

require 'digest'

module Ceradoc
  module I18n
    # Placeholder transplant (i18n M2, #393): translated text moves INTO
    # the original tree's structure — structure is NEVER rebuilt. The
    # map is built from an aligned pair; a noop (identity) translation
    # must round-trip to the original tree, which is the slice's gate.
    module Transplant
      module_function

      # Pair the two trees unit-by-unit into an AlignmentMap. The trees
      # must be structurally aligned (M1b); pairing is by order.
      def build_map(base, translated, source_lang:, target_lang:, engine: 'noop')
        base_sections = sections_of(base)
        translated_sections = sections_of(translated)
        raise ArgumentError, 'trees are not structurally aligned (section counts differ)' unless base_sections.size == translated_sections.size

        units = base_sections.zip(translated_sections).map do |b, t|
          AlignmentUnit.new(
            key: b.id.to_s,
            source_digest: digest(b),
            translated_digest: digest(t),
            status: 'mt',
            provenance: AlignmentProvenance.new(engine: engine, date: Date.today.iso8601,
                                                source_digest: digest(b))
          )
        end

        AlignmentMap.new(source_lang: source_lang, target_lang: target_lang, units: units)
      end

      # Apply the translated texts onto a copy of the base tree at the
      # mapped positions. Only paragraph text moves — the skeleton is
      # the base tree's, always.
      def transplant(base, translated)
        copy = base.class.from_hash(base.to_hash)
        sections_of(copy).zip(sections_of(translated)) do |copy_section, translated_section|
          paragraphs_of(copy_section).zip(paragraphs_of(translated_section)) do |copy_para, translated_para|
            copy_para.content = translated_para.content
          end
        end
        copy
      end

      def sections_of(node)
        Array(node.children).select { |c| c.is_a?(CoreModel::StructuralElement) }
      end

      def paragraphs_of(section)
        Array(section.children).select { |c| c.is_a?(CoreModel::ParagraphBlock) }
      end

      def digest(section)
        Digest::SHA256.hexdigest([section.title, *paragraphs_of(section).map(&:content)].join("\n"))
      end
    end
  end
end
