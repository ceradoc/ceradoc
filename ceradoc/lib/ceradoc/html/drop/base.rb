# frozen_string_literal: true

require 'liquid'

module Ceradoc
  module Html
    module Drop
      class Base < Liquid::Drop
        # Drop classes with no model binding (Base itself).
        NO_MODELS = [].freeze
        private_constant :NO_MODELS

        class << self
          # Declare the CoreModel class(es) this drop presents. DropFactory
          # derives the model → drop table from these declarations.
          def for_model(*model_classes)
            @model_classes = (@model_classes || NO_MODELS) + model_classes
            @model_classes.freeze
          end

          def model_classes
            @model_classes || NO_MODELS
          end
        end

        attr_reader :model

        def initialize(model)
          super() # Liquid::Drop#initialize takes no arguments
          @model = model
        end

        def to_liquid
          self
        end

        def template_type
          self.class.name
              .split('::').last
              .sub(/Drop$/, '')
              .gsub(/([A-Z])/, '_\1')
              .downcase
              .sub(/^_/, '')
        end

        def id
          @model.id
        end

        def title
          optional_text(@model.title)
        end

        protected

        def optional_text(value)
          return nil unless value && !value.to_s.empty?

          Escape.escape_html(value)
        end

        def extract_text(content)
          case content
          when nil then ''
          when String then content
          when Array then content.map { |c| extract_text(c) }.join
          when CoreModel::InlineElement
            content.text || extract_text(content.content)
          when CoreModel::TextContent
            content.text.to_s
          when CoreModel::Base
            TitleText.resolve(content).to_s
          else
            content.to_s
          end
        end

        def content_to_liquid(content)
          DropFactory.create(content)
        end

        def children_to_liquid(children)
          return [] unless children

          children.map { |child| DropFactory.create(child) }
        end
      end
    end
  end
end
