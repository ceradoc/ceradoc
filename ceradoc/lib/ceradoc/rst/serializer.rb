# frozen_string_literal: true

module Ceradoc
  module Rst
    # RST model -> reStructuredText text.
    #
    # Takes the RST MODEL, never `CoreModel::Base`: CoreModel reaches this
    # class through {Transform::FromCoreModel} only (`Ceradoc::Rst.serialize`
    # routes it). Transform and serializer stay separate concerns.
    module Serializer
      autoload :Base, "#{__dir__}/serializer/base"
      autoload :Serializers, "#{__dir__}/serializer/serializers"

      class << self
        # @param model [Ceradoc::Rst::Model::Base] the RST model to emit
        # @return [String] reStructuredText source
        def serialize(model, _options = {})
          unless model.is_a?(Ceradoc::Rst::Model::Base)
            raise ArgumentError,
                  "Rst::Serializer takes a Ceradoc::Rst::Model node, got #{model.class} " \
                  '(route CoreModel through Ceradoc::Rst::Transform::FromCoreModel)'
          end

          Serializers.serializer_for(model).serialize(model)
        end
      end
    end
  end
end
