# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      # Container for document-level attributes.
      #
      # DocumentAttributes holds key-value pairs that define document metadata
      # and configuration options. These are the `:key: value` declarations at
      # the top of an AsciiDoc file.
      #
      # Wire shape: the generated `key_value` mapping (DataSerialization),
      # i.e. `{'model' => 'DocumentAttributes', 'data' => [...]}`. A
      # hand-rolled `to_hash` here would shadow the lutaml-model one and
      # silently drop every attribute on the `from_hash` lane (#610).
      #
      # @!attribute [r] data
      #   @return [Array<Attribute>] Array of attribute key-value pairs
      #
      # @example Access attributes
      #   attrs = Ceradoc::AsciiDoc::Model::DocumentAttributes.new
      #   attrs.data << Ceradoc::AsciiDoc::Model::Attribute.new("author", "John Doe")
      #   attrs.get_attribute("author") # => "John Doe"
      #
      # @example Get specific attribute
      #   value = attrs.get_attribute("author")
      #
      class DocumentAttributes < Base
        attribute :data, Attribute, collection: true

        def get_attribute(name)
          return nil if data.nil?

          attribute = data.find { |attr| attr.key.to_s == name.to_s }
          attribute&.value
        end
      end
    end
  end
end
