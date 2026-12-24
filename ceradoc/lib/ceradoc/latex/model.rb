# frozen_string_literal: true

module Ceradoc
  module Latex
    # Typed LaTeX parsing model. Input parsing only: output targets are
    # produced through CoreModel and the target format's own serializer.
    module Model
      class Base < Lutaml::Model::Serializable; end

      class Inline < Base
        attribute :type, :string
        attribute :content, :string
        attribute :target, :string
        attribute :children, Inline, collection: true
      end

      class TableCell < Base
        attribute :content, :string
        attribute :inlines, Inline, collection: true
      end

      class TableRow < Base
        attribute :cells, TableCell, collection: true
      end

      class Block < Base
        attribute :type, :string
        attribute :content, :string
        attribute :title, :string
        attribute :level, :integer
        attribute :language, :string
        attribute :src, :string
        attribute :alt, :string
        attribute :caption, :string
        attribute :label, :string
        attribute :columns, :string
        attribute :inlines, Inline, collection: true
        attribute :blocks, Block, collection: true
        attribute :items, Block, collection: true
        attribute :rows, TableRow, collection: true
      end

      class Document < Base
        attribute :title, :string
        attribute :author, :string
        attribute :date, :string
        attribute :documentclass, :string
        attribute :blocks, Block, collection: true
      end
    end
  end
end
