# frozen_string_literal: true

require 'parsanol'

module Ceradoc
  module AsciiDoc
    # Compatibility namespace for parser-tree helpers still used by the
    # builder. The AST -> model transformer implementation is native (#543).
    class Transformer < Parsanol::Transform
      autoload :AttributeListNormalizer, "#{__dir__}/transformer/attribute_list_normalizer"
    end
  end
end
