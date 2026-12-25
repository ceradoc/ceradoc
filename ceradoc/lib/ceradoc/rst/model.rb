# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module Rst
    # Typed reStructuredText document model.
    #
    # One class per file, all descending from {Base}. The wire shape is
    # declared with `key_value` blocks (framework-generated serialization
    # only — no hand-rolled to_h/from_h anywhere), and heterogeneous
    # collections dispatch through the frozen {Base::TYPE_TO_CLASS} table,
    # the same shape as Ceradoc::Mirror::Node.
    module Model
      # docutils' section-adornment order: a level with no recorded
      # adornment serializes with the character at its position.
      ADORNMENTS = %w[= - ~ ^ " ' ` : + * _ # < >].freeze

      # @param level [Integer] 1-based section level
      # @param offset [Integer] adornment positions already taken: a
      #   document title occupies the first one, because reStructuredText
      #   assigns hierarchy by order of first use of an adornment style
      # @return [String] the adornment character for that level
      def self.adornment_for(level, offset: 0)
        index = level.to_i - 1 + offset
        ADORNMENTS[index.clamp(0, ADORNMENTS.length - 1)]
      end

      class Base < Lutaml::Model::Serializable
        # Polymorphic class map: demodulized wire discriminator → full
        # class name. Populated by the walker at the bottom of this file
        # and frozen there.
        TYPE_TO_CLASS = {} # rubocop:disable Style/MutableConstant -- populated by the walker, frozen below
        POLYMORPHIC = { attribute: 'type', class_map: TYPE_TO_CLASS }.freeze

        # Wire discriminator, mirroring CoreModel::Base#type.
        attribute :type, :string, default: -> { self.class.name.to_s.split('::').last }

        key_value do
          map 'type', to: :type, render_default: true
        end
      end

      # ---- document structure ----
      autoload :Title, "#{__dir__}/model/title"
      autoload :Document, "#{__dir__}/model/document"
      autoload :Section, "#{__dir__}/model/section"
      autoload :Transition, "#{__dir__}/model/transition"
      autoload :Paragraph, "#{__dir__}/model/paragraph"

      # ---- lists ----
      autoload :BulletList, "#{__dir__}/model/bullet_list"
      autoload :EnumeratedList, "#{__dir__}/model/enumerated_list"
      autoload :ListItem, "#{__dir__}/model/list_item"
      autoload :DefinitionList, "#{__dir__}/model/definition_list"
      autoload :DefinitionTerm, "#{__dir__}/model/definition_term"
      autoload :Definition, "#{__dir__}/model/definition"

      # ---- field lists / metadata ----
      autoload :FieldList, "#{__dir__}/model/field_list"
      autoload :Field, "#{__dir__}/model/field"

      # ---- quoted / line / verbatim blocks ----
      autoload :BlockQuote, "#{__dir__}/model/block_quote"
      autoload :LineBlock, "#{__dir__}/model/line_block"
      autoload :LineBlockLine, "#{__dir__}/model/line_block_line"
      autoload :LiteralBlock, "#{__dir__}/model/literal_block"
      autoload :DoctestBlock, "#{__dir__}/model/doctest_block"
      autoload :Comment, "#{__dir__}/model/comment"
      autoload :RawBlock, "#{__dir__}/model/raw_block"

      # ---- explicit markup ----
      autoload :Directive, "#{__dir__}/model/directive"
      autoload :DirectiveOption, "#{__dir__}/model/directive_option"
      autoload :Footnote, "#{__dir__}/model/footnote"
      autoload :Citation, "#{__dir__}/model/citation"
      autoload :SubstitutionDefinition, "#{__dir__}/model/substitution_definition"
      autoload :Target, "#{__dir__}/model/target"

      # ---- tables ----
      autoload :Table, "#{__dir__}/model/table"
      autoload :GridTable, "#{__dir__}/model/grid_table"
      autoload :SimpleTable, "#{__dir__}/model/simple_table"
      autoload :TableRow, "#{__dir__}/model/table_row"
      autoload :TableCell, "#{__dir__}/model/table_cell"

      # ---- inline markup ----
      autoload :Text, "#{__dir__}/model/text"
      autoload :Emphasis, "#{__dir__}/model/emphasis"
      autoload :Strong, "#{__dir__}/model/strong"
      autoload :Literal, "#{__dir__}/model/literal"
      autoload :InterpretedText, "#{__dir__}/model/interpreted_text"
      autoload :Reference, "#{__dir__}/model/reference"
      autoload :FootnoteReference, "#{__dir__}/model/footnote_reference"
      autoload :CitationReference, "#{__dir__}/model/citation_reference"
      autoload :SubstitutionReference, "#{__dir__}/model/substitution_reference"
      autoload :InlineTarget, "#{__dir__}/model/inline_target"
    end
  end
end

# Load-time side effect: force every model constant so the polymorphic
# class map is complete, then freeze it. Classes are autoloaded, so the
# walker must run after every autoload entry above is registered — the
# same ordering contract as Ceradoc::CoreModel::Serialization.
module Ceradoc
  module Rst
    module Model
      constants.each do |name|
        klass = const_get(name)
        next unless klass.is_a?(Class) && klass < Base

        Base::TYPE_TO_CLASS[klass.name.to_s.split('::').last] = klass.name
      end
      Base::TYPE_TO_CLASS.freeze
    end
  end
end
