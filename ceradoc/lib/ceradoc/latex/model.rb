# frozen_string_literal: true

module Ceradoc
  module Latex
    # Typed LaTeX parsing model. Input parsing only: output targets are
    # produced through CoreModel and the target format's own serializer.
    #
    # One class per LaTeX construct — the class IS the element identity, so
    # every dispatch site is class dispatch (`case node when Model::Section`)
    # and no string `type` is ever compared. `type` still rides the wire as
    # the discriminator lutaml needs to rebuild a polymorphic tree (see
    # Serialization), exactly like CoreModel and ceradoc-mirror.
    module Model
      # Wire discriminator: the demodulized class name of any model class.
      def self.demodulized_name(klass)
        klass.name.to_s.split('::').last
      end

      autoload :Base, "#{__dir__}/model/base"
      autoload :Block, "#{__dir__}/model/block"
      autoload :BlockContainer, "#{__dir__}/model/block_container"
      autoload :Inline, "#{__dir__}/model/inline"
      autoload :InlineContainer, "#{__dir__}/model/inline_container"

      autoload :Document, "#{__dir__}/model/document"
      autoload :Metadata, "#{__dir__}/model/metadata"

      autoload :Section, "#{__dir__}/model/section"
      autoload :Paragraph, "#{__dir__}/model/paragraph"
      autoload :Verbatim, "#{__dir__}/model/verbatim"
      autoload :MathBlock, "#{__dir__}/model/math_block"
      autoload :Image, "#{__dir__}/model/image"
      autoload :Figure, "#{__dir__}/model/figure"
      autoload :Caption, "#{__dir__}/model/caption"
      autoload :QuoteBlock, "#{__dir__}/model/quote_block"
      autoload :Environment, "#{__dir__}/model/environment"
      autoload :RawEnvironment, "#{__dir__}/model/raw_environment"
      autoload :RawBlock, "#{__dir__}/model/raw_block"
      autoload :OrderedList, "#{__dir__}/model/ordered_list"
      autoload :UnorderedList, "#{__dir__}/model/unordered_list"
      autoload :DescriptionList, "#{__dir__}/model/description_list"
      autoload :ListItem, "#{__dir__}/model/list_item"

      autoload :Table, "#{__dir__}/model/table"
      autoload :TableRow, "#{__dir__}/model/table_row"
      autoload :TableCell, "#{__dir__}/model/table_cell"

      autoload :Text, "#{__dir__}/model/text"
      autoload :InlineMath, "#{__dir__}/model/inline_math"
      autoload :Bold, "#{__dir__}/model/bold"
      autoload :Italic, "#{__dir__}/model/italic"
      autoload :Monospace, "#{__dir__}/model/monospace"
      autoload :Underline, "#{__dir__}/model/underline"
      autoload :Smallcaps, "#{__dir__}/model/smallcaps"
      autoload :Strikethrough, "#{__dir__}/model/strikethrough"
      autoload :CrossReference, "#{__dir__}/model/cross_reference"
      autoload :Citation, "#{__dir__}/model/citation"
      autoload :Link, "#{__dir__}/model/link"
      autoload :Multicolumn, "#{__dir__}/model/multicolumn"
      autoload :Footnote, "#{__dir__}/model/footnote"
      autoload :LineBreak, "#{__dir__}/model/line_break"
      autoload :RawInline, "#{__dir__}/model/raw_inline"

      # Load-order side effect: populates TYPE_TO_CLASS and declares the
      # key_value mappings for every class above (the same walker contract
      # CoreModel and ceradoc-mirror use). `const_get` triggers each
      # autoload, so the registry is complete regardless of the order the
      # classes were first referenced in.
      autoload :Serialization, "#{__dir__}/model/serialization"
      const_get(:Serialization)
    end
  end
end
