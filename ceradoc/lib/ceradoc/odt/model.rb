# frozen_string_literal: true

module Ceradoc
  module Odt
    # Typed ODT parsing model (OpenDocument text input only; no writer).
    # Pure data classes: serialization lives in Ceradoc::Odt::Transform.
    module Model
      class Base < Lutaml::Model::Serializable; end

      class Style < Base
        attribute :name, :string
        attribute :family, :string
        attribute :bold, :boolean
        attribute :italic, :boolean
        attribute :underline, :boolean
        attribute :monospace, :boolean
      end

      class Metadata < Base
        attribute :title, :string
        attribute :creator, :string
        attribute :description, :string
        attribute :language, :string
        attribute :date, :string
        attribute :subject, :string
        attribute :keywords, :string, collection: true
      end

      class Inline < Base
        attribute :type, :string
        attribute :content, :string
        attribute :target, :string
        attribute :children, Inline, collection: true
      end

      class Block < Base
        attribute :type, :string
        attribute :level, :integer
        attribute :content, :string
        attribute :style, :string
        attribute :list_style, :string
        attribute :inlines, Inline, collection: true
        attribute :blocks, Block, collection: true
        attribute :items, Block, collection: true
        attribute :src, :string
        attribute :alt, :string
      end

      class TableCell < Base
        attribute :blocks, Block, collection: true
        attribute :header, :boolean, default: -> { false }
        attribute :colspan, :integer
        attribute :rowspan, :integer
      end

      class TableRow < Base
        attribute :cells, TableCell, collection: true
        attribute :header, :boolean, default: -> { false }
      end

      # Table rows reference TableRow, which itself references Block —
      # declare the attribute once TableRow is defined.
      class Block
        attribute :rows, TableRow, collection: true
      end

      class Document < Base
        attribute :metadata, Metadata
        attribute :styles, Style, collection: true
        attribute :blocks, Block, collection: true
      end
    end
  end
end
