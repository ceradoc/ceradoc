# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      # Registers all default CoreModel -> AsciiDoc transformers from the
      # declared correspondence table (SSOT stage 3, ceradoc#387): the
      # class->hook mappings live in grammar/ceradoc-adoc.correspondences.yml
      # and are applied by Transform::Correspondence.
      module FromCoreModelRegistrations
        class << self
          def register_all!
            Correspondence.register_from_core!
          end
        end
      end
    end
  end
end
