# frozen_string_literal: true

module Ceradoc
  module Markdown
    # Represents a triple-colon (`::: role{attrs} ... :::`) extension
    # block:
    #
    #   ::: requirement{#req-1 identifier=/req/pdf/header}
    #   The processor SHALL implement all CommonMark features.
    #   :::
    #
    # `name` is the role; the optional attribute list carries the id,
    # classes and named values (the same vocabulary as AttributeList).
    class ExtensionBlock < Base
      attribute :name, :string
      attribute :content, :string
    end
  end
end
