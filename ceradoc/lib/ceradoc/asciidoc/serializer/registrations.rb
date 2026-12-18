# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Serializer
      # Trigger loading of all serializer registrations.
      #
      # Each serializer file self-registers when loaded via
      # `ElementRegistry.register(...)` at file bottom. The autoload
      # entries declared on the Serializers (and nested serializer)
      # modules are the single source of truth for "which serializers
      # exist" — adding a file and its autoload is the only step required
      # for it to register.
      module Registrations
        class << self
          def load_all!
            load_namespace(Serializers)
            true
          end

          private

          def load_namespace(namespace)
            namespace.constants(false).each do |name|
              const = namespace.const_get(name)
              next unless const.is_a?(Module) && !const.is_a?(Class)

              load_namespace(const)
            end
          end
        end

        load_all!
      end
    end
  end
end
