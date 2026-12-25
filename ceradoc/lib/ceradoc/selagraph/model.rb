# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # The Selagraph per-format document model.
    #
    # One typed class per syntactic construct, mirroring the layout of
    # {Ceradoc::Markdown::Model}. Models own only the Selagraph format:
    # they never render another format and never carry a hand-rolled
    # `to_h`/`from_h` — every wire name comes from the generated
    # `key_value` mappings declared by {DataSerialization}.
    module Model
      # Base class for every Selagraph model object.
      class Base < Lutaml::Model::Serializable
        # Wire discriminator (the #1292 loader lane): the demodulized class
        # name, emitted by the generated key_value mappings so polymorphic
        # collections resolve through TYPE_TO_CLASS on load.
        attribute :model_type, :string, default: lambda {
          self.class.name.to_s.split('::').last
        }

        attribute :id, :string
        attribute :source_line, :integer

        # The AsciiDoc-inherited block header: a `.Title` line, `[[anchor]]`
        # lines and `[attribute]` lines all belong to the block that follows
        # them, so every block can carry them.
        attribute :title, :string
        attribute :anchors, :string, collection: true
        attribute :block_attributes, :string, collection: true

        # Visit pattern for traversing the model tree.
        def self.visit(element, &block)
          return element if element.nil?

          element = yield element, :pre
          element = case element
                    when self then element.visit(&block)
                    when Array then element.map { |child| visit(child, &block) }.flatten.compact
                    else element
                    end
          yield element, :post
        end

        def visit(&block)
          self.class.attributes.each_key do |attr_name|
            child = public_send(attr_name)
            result = self.class.visit(child, &block)
            public_send(:"#{attr_name}=", result) if result != child
          end
          self
        end
      end

      # A typed `key: value` pair — the atom every structured Selagraph
      # block (module configuration, metadata, term fields) is built from.
      # No model carries a raw Hash.
      class NamedValue < Base
        attribute :name, :string
        attribute :value, :string

        key_value do
          map 'name', to: :name
          map 'value', to: :value
        end
      end

      # ---- document frame ----
      autoload :Document, "#{__dir__}/model/document"
      autoload :Preamble, "#{__dir__}/model/preamble"
      autoload :Shebang, "#{__dir__}/model/shebang"
      autoload :ModuleImport, "#{__dir__}/model/module_import"
      autoload :ModeDirective, "#{__dir__}/model/mode_directive"

      # ---- interpretive layer: an authored vocabulary ----
      autoload :ModuleDeclaration, "#{__dir__}/model/module_declaration"
      autoload :TypeDeclaration, "#{__dir__}/model/type_declaration"
      autoload :MetaDeclaration, "#{__dir__}/model/meta_declaration"
      autoload :MetaField, "#{__dir__}/model/meta_field"
      autoload :FunctionDeclaration, "#{__dir__}/model/function_declaration"
      autoload :FunctionParameter, "#{__dir__}/model/function_parameter"

      # ---- interpretive layer: the expression AST ----
      autoload :Expression, "#{__dir__}/model/expression"
      autoload :LiteralExpression, "#{__dir__}/model/literal_expression"
      autoload :PathExpression, "#{__dir__}/model/path_expression"
      autoload :PathStep, "#{__dir__}/model/path_step"
      autoload :BinaryExpression, "#{__dir__}/model/binary_expression"
      autoload :UnaryExpression, "#{__dir__}/model/unary_expression"
      autoload :CallExpression, "#{__dir__}/model/call_expression"
      autoload :ListExpression, "#{__dir__}/model/list_expression"
      autoload :ForExpression, "#{__dir__}/model/for_expression"

      # ---- interpretive layer: derivation and conformance ----
      autoload :RuleDeclaration, "#{__dir__}/model/rule_declaration"
      autoload :AssertStatement, "#{__dir__}/model/assert_statement"

      # ---- named brace blocks ----
      autoload :ConfigEntry, "#{__dir__}/model/config_entry"
      autoload :ModuleConfig, "#{__dir__}/model/module_config"
      autoload :MetadataBlock, "#{__dir__}/model/metadata_block"

      # ---- statements ----
      autoload :Argument, "#{__dir__}/model/argument"
      autoload :Assignment, "#{__dir__}/model/assignment"
      autoload :MethodCall, "#{__dir__}/model/method_call"
      autoload :ReviewAnnotation, "#{__dir__}/model/review_annotation"
      autoload :Term, "#{__dir__}/model/term"

      # ---- structure ----
      autoload :Attribute, "#{__dir__}/model/attribute"
      autoload :DocumentAttribute, "#{__dir__}/model/document_attribute"
      autoload :BlockAttribute, "#{__dir__}/model/block_attribute"
      autoload :BlockTitle, "#{__dir__}/model/block_title"
      autoload :Anchor, "#{__dir__}/model/anchor"
      autoload :Section, "#{__dir__}/model/section"
      autoload :Paragraph, "#{__dir__}/model/paragraph"
      autoload :Admonition, "#{__dir__}/model/admonition"
      autoload :CommentLine, "#{__dir__}/model/comment_line"
      autoload :CommentBlock, "#{__dir__}/model/comment_block"
      autoload :DelimitedBlock, "#{__dir__}/model/delimited_block"
      autoload :Definition, "#{__dir__}/model/definition"

      # ---- prose blocks ----
      autoload :Image, "#{__dir__}/model/image"
      autoload :List, "#{__dir__}/model/list"
      autoload :ListItem, "#{__dir__}/model/list_item"
      autoload :Table, "#{__dir__}/model/table"
      autoload :TableRow, "#{__dir__}/model/table_row"
      autoload :TableCell, "#{__dir__}/model/table_cell"
      autoload :Bibliography, "#{__dir__}/model/bibliography"
      autoload :BibliographyEntry, "#{__dir__}/model/bibliography_entry"

      # ---- inline layer ----
      autoload :Text, "#{__dir__}/model/inline"
      autoload :Interpolation, "#{__dir__}/model/inline"
      autoload :Insertion, "#{__dir__}/model/inline"
      autoload :CrossReference, "#{__dir__}/model/inline"
      autoload :Stem, "#{__dir__}/model/inline"
      autoload :Footnote, "#{__dir__}/model/inline"
      autoload :FootnoteReference, "#{__dir__}/model/inline"
      autoload :RoleSpan, "#{__dir__}/model/inline"
      autoload :Entity, "#{__dir__}/model/inline"
      autoload :Escape, "#{__dir__}/model/inline"
      autoload :Bold, "#{__dir__}/model/inline"
      autoload :Italic, "#{__dir__}/model/inline"
      autoload :Monospace, "#{__dir__}/model/inline"
      autoload :Superscript, "#{__dir__}/model/inline"
      autoload :Subscript, "#{__dir__}/model/inline"
      autoload :Link, "#{__dir__}/model/inline"

      # ---- declaration lists and typed-block fields ----
      # Reopened after the model autoloads, for the same load-order reason
      # CoreModel reopens Base in base_attributes.rb: Attribute and
      # NamedValue are model classes and Base's own definition above runs
      # before their autoload entries exist.
      class Base
        # The `key: value` declarations of a block's declaration list
        # (`[type: …, lang: …]`), carried as typed data beside the verbatim
        # block attribute line.
        attribute :declarations, Attribute, collection: true
        # The field lines at the head of a typed block, one per filled slot.
        attribute :fields, NamedValue, collection: true

        # The value of the declaration +name+, or nil when the node
        # declares none.
        def declaration(name)
          return nil unless attribute_exist?(:declarations)

          found = Array(declarations).find { |entry| entry.key == name }
          found&.value
        end

        # The declared semantic type — `type:` in a declaration list — or
        # nil for an untyped node.
        def semantic_type
          declaration('type')
        end

        # The `lang:` declaration of a localization variant.
        def lang
          declaration('lang')
        end

        # The `script:` declaration of a localization variant.
        def script
          declaration('script')
        end

        # The `tag:` declaration aligning a variant with its construct.
        def tag
          declaration('tag')
        end
      end

      # Data-serialization walker (load-time side effect, #384/#1292
      # lane): generated key_value mappings with the `model` discriminator
      # and the polymorphic class maps, plus the frozen TYPE_TO_CLASS
      # registry. Declared empty, populated by the walk, frozen after.
      TYPE_TO_CLASS = {} # rubocop:disable Style/MutableConstant -- populated by walk!, frozen there
      POLYMORPHIC = { attribute: 'model', class_map: TYPE_TO_CLASS }.freeze

      autoload :DataSerialization, "#{__dir__}/model/data_serialization"
      const_get(:DataSerialization)
      DataSerialization.walk!
    end
  end
end
