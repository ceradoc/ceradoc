# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      # Registers the default AsciiDoc -> CoreModel transformers from the
      # declared correspondence table (SSOT stage 3, ceradoc#387): the
      # class->hook mappings live in grammar/ceradoc-adoc.correspondences.yml
      # and are applied by Transform::Correspondence.
      module ToCoreModelRegistrations
        class << self
          def register_all!
            Correspondence.register_to_core!
          end
        end
      end
    end
  end
end
