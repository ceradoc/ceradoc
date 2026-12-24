# frozen_string_literal: true

module Ceradoc
  module Cham
    # Typed parsing model for CHAM (one model, both cham.md and cham.adoc
    # syntax representations). Pure data classes: serialization lives in
    # Ceradoc::Cham::Serializer.
    module Model
      class Base < Lutaml::Model::Serializable; end

      class Contributor < Base
        attribute :ref, :string
        attribute :role, :string
        attribute :title, :string

        key_value do
          map 'ref', to: :ref
          map 'role', to: :role
          map 'title', to: :title
        end
      end

      class Date < Base
        attribute :dynasty, :string
        attribute :era, :string
        attribute :era_code, :string
        attribute :era_year, :integer
        attribute :sexagenary, :string
        attribute :iso, :integer
        attribute :circa, :boolean
        attribute :iso_range, :string

        key_value do
          map 'dynasty', to: :dynasty
          map 'era', to: :era
          map 'eraCode', to: :era_code
          map 'era_year', to: :era_year
          map 'sexagenary', to: :sexagenary
          map 'iso', to: :iso
          map 'circa', to: :circa
          map 'iso_range', to: :iso_range
        end
      end

      class SourceRange < Base
        attribute :start, :string
        attribute :end, :string
        attribute :chapter, :string
        attribute :juan, :string
        attribute :section, :string

        key_value do
          map 'start', to: :start
          map 'end', to: :end
          map 'chapter', to: :chapter
          map 'juan', to: :juan
          map 'section', to: :section
        end
      end

      class Source < Base
        attribute :text, :string
        attribute :text_ref, :string
        attribute :piece_ref, :integer
        attribute :edition, :string
        attribute :publisher, :string
        attribute :page, :string
        attribute :relation, :string, default: -> { 'standalone' }
        attribute :range, SourceRange

        key_value do
          map 'text', to: :text
          map 'textRef', to: :text_ref
          map 'pieceRef', to: :piece_ref
          map 'edition', to: :edition
          map 'publisher', to: :publisher
          map 'page', to: :page
          map 'relation', to: :relation, render_default: true
          map 'range', to: :range
        end
      end

      class HierarchyLevel < Base
        attribute :level, :string
        attribute :index, :integer
        attribute :label, :string
        attribute :parent, :string

        key_value do
          map 'level', to: :level
          map 'index', to: :index
          map 'label', to: :label
          map 'parent', to: :parent
        end
      end

      class Frontmatter < Base
        attribute :type, :string, default: -> { 'primary' }
        attribute :id, :string
        attribute :title, :string
        attribute :title_en, :string
        attribute :contributors, Contributor, collection: true
        attribute :date, Date
        attribute :genre, :string
        attribute :source, Source
        attribute :hierarchy, HierarchyLevel, collection: true
        attribute :base, :string
        attribute :contributor, :string
        attribute :role, :string
        attribute :dynasty, :string
        attribute :era, :string
        attribute :era_code, :string
        attribute :era_year, :integer
        attribute :iso, :integer
        attribute :nature, :string
        attribute :part, :integer
        attribute :group, :string

        key_value do
          map 'id', to: :id
          map 'title', to: :title
          map 'title-en', to: :title_en
          map 'contributors', to: :contributors
          map 'date', to: :date
          map 'genre', to: :genre
          map 'source', to: :source
          map 'hierarchy', to: :hierarchy
          map 'base', to: :base
          map 'contributor', to: :contributor
          map 'role', to: :role
          map 'dynasty', to: :dynasty
          map 'era', to: :era
          map 'eraCode', to: :era_code
          map 'era_year', to: :era_year
          map 'iso', to: :iso
          map 'nature', to: :nature
          map 'part', to: :part
          map 'group', to: :group
        end
      end

      class TextBlock < Base
        attribute :section_index, :integer
        attribute :block_index_in_section, :integer
        attribute :text, :string
        attribute :display, :string
        attribute :source, :string
        attribute :line_start, :integer
        attribute :line_end, :integer
        attribute :text_section_index, :integer
        attribute :role, :string
      end

      class Marker < Base
        attribute :id, :integer
        attribute :section_index, :integer
        attribute :block_index, :integer
        attribute :block_index_in_section, :integer
        attribute :offset, :integer
        attribute :length, :integer
        attribute :text, :string
        attribute :line, :integer
        attribute :column, :integer
      end

      class TextSection < Base
        attribute :level, :string
        attribute :label, :string
        attribute :index, :integer
        attribute :start_block, :integer
        attribute :end_block, :integer
      end

      class AnnotationParam < Base
        attribute :key, :string
        attribute :value, :string
        attribute :resolved_value, :string
      end

      class AnnotationTarget < Base
        attribute :type, :string
        attribute :marker_id, :integer
        attribute :line, :integer
        attribute :char, :integer
        attribute :end_offset, :integer
        attribute :quote, :string
        attribute :verse_hint, :integer
      end

      class AnnotationSectionMeta < Base
        attribute :contributor, :string
        attribute :role, :string
        attribute :dynasty, :string
        attribute :era, :string
        attribute :era_code, :string
        attribute :era_year, :integer
        attribute :iso, :integer
        attribute :nature, :string
        attribute :extra, AnnotationParam, collection: true
      end

      class AnnotationEntry < Base
        attribute :target, AnnotationTarget
        attribute :kind, :string
        attribute :params, AnnotationParam, collection: true
        attribute :headword, :string
        attribute :value, :string
        attribute :resolved_value, :string
        attribute :line, :integer
        attribute :column, :integer
      end

      class AnnotationSection < Base
        attribute :name, :string
        attribute :meta, AnnotationSectionMeta
        attribute :entries, AnnotationEntry, collection: true
        attribute :line, :integer
        attribute :column, :integer
      end

      class Layer < Base
        attribute :name, :string
        attribute :label, :string
        attribute :order, :integer
        attribute :parent, :string
        attribute :base, :string

        key_value do
          map 'name', to: :name
          map 'label', to: :label
          map 'order', to: :order
          map 'parent', to: :parent
          map 'base', to: :base
        end
      end

      class RegistryEntry < Base
        attribute :key, :string
        attribute :value, :string
        attribute :target, :string

        key_value do
          map 'key', to: :key
          map 'value', to: :value
          map 'target', to: :target
        end
      end

      class Lexicon < Base
        attribute :id, :string
        attribute :name, :string
        attribute :entries, RegistryEntry, collection: true

        key_value do
          map 'id', to: :id
          map 'name', to: :name
          map 'entries', to: :entries
        end
      end

      class Registry < Base
        attribute :id, :string
        attribute :name, :string
        attribute :kind, :string
        attribute :entries, RegistryEntry, collection: true

        key_value do
          map 'id', to: :id
          map 'name', to: :name
          map 'kind', to: :kind
          map 'entries', to: :entries
        end
      end

      class PartConfiguration < Base
        attribute :id, :string
        attribute :part, :integer
        attribute :group, :string
        attribute :title, :string
        attribute :order, :integer
        attribute :base, :string

        key_value do
          map 'id', to: :id
          map 'part', to: :part
          map 'group', to: :group
          map 'title', to: :title
          map 'order', to: :order
          map 'base', to: :base
        end
      end

      class BookConfiguration < Base
        attribute :id, :string
        attribute :title, :string
        attribute :parts, PartConfiguration, collection: true
        attribute :layers, Layer, collection: true
        attribute :lexicons, Lexicon, collection: true
        attribute :registries, Registry, collection: true

        key_value do
          map 'id', to: :id
          map 'title', to: :title
          map 'parts', to: :parts
          map 'layers', to: :layers
          map 'lexicons', to: :lexicons
          map 'registries', to: :registries
        end
      end

      class Document < Base
        attribute :frontmatter, Frontmatter
        attribute :text_blocks, TextBlock, collection: true
        attribute :markers, Marker, collection: true
        attribute :text_sections, TextSection, collection: true
        attribute :sections, AnnotationSection, collection: true
        attribute :representation, :string, default: -> { 'markdown' }
        attribute :parts, Document, collection: true
        attribute :book, BookConfiguration
        attribute :layers, Layer, collection: true
        attribute :lexicons, Lexicon, collection: true
        attribute :registries, Registry, collection: true
        attribute :diagnostics, Ceradoc::Lint::Diagnostic, collection: true
      end
    end
  end
end
