# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A directive: `.. name:: argument`, its field-list options and its
      # indented content.
      class Directive < Base
        attribute :name, :string
        attribute :argument, :string
        attribute :options, DirectiveOption, collection: true, default: []
        # An empty body is the empty string, not nil: the parser records the
        # directive's body text, and the generated loader must rebuild the
        # same value when the mapping omits an empty content.
        attribute :content, :string, default: -> { '' }
        attribute :blocks, Base, collection: true, default: []

        key_value do
          map 'name', to: :name
          map 'argument', to: :argument
          map 'options', to: :options
          map 'content', to: :content
          map 'blocks', to: :blocks, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
