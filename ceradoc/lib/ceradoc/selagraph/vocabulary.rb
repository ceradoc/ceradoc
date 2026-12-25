# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # The vocabulary an interpretive document works against: the semantic
    # types, metadata groups and function signatures declared by its
    # `module` blocks (and by any modules supplied to evaluation).
    #
    # The table is immutable and shareable — every string, array and entry
    # is frozen — so the same Vocabulary may be handed to a Ractor.
    class Vocabulary
      # A declared semantic type, qualified by its module
      # (`iso-standard.clause`).
      class TypeEntry
        attr_reader :qualified_name, :module_name, :name, :extends, :requires, :allows, :title_mode

        def initialize(qualified_name:, module_name:, name:, extends: nil, requires: [],
                       allows: [], title_mode: nil)
          @qualified_name = qualified_name
          @module_name = module_name
          @name = name
          @extends = extends
          @requires = requires
          @allows = allows
          @title_mode = title_mode
          freeze
        end

        # The names of the types this type inherits from, itself first. A
        # parent is written either qualified (`m.section`) or as a sibling
        # of the declaration (`section`).
        def chain(vocabulary)
          names = []
          entry = self
          while entry && !names.include?(entry.qualified_name)
            names << entry.qualified_name
            entry = vocabulary.resolve(entry.extends, entry.module_name)
          end
          names
        end

        # Every `allows:` slot along the inheritance chain.
        def allowed_slots(vocabulary)
          chain(vocabulary).filter_map { |name| vocabulary.type(name) }
                           .flat_map(&:allows).uniq
        end
      end

      # A declared module and the qualified names it contributes.
      class ModuleEntry
        attr_reader :name, :types, :metas, :functions

        def initialize(name:, types: [], metas: [], functions: [])
          @name = name
          @types = types
          @metas = metas
          @functions = functions
          freeze
        end
      end

      # A declared function signature.
      class FunctionEntry
        attr_reader :qualified_name, :module_name, :name, :params, :result

        def initialize(qualified_name:, module_name:, name:, params: [], result: nil)
          @qualified_name = qualified_name
          @module_name = module_name
          @name = name
          @params = params
          @result = result
          freeze
        end
      end

      class << self
        def empty
          new(types: {}.freeze, modules: {}.freeze, functions: {}.freeze)
        end

        # Build the table from model declarations. Returns a frozen,
        # shareable Vocabulary.
        def build(declarations)
          types = {}
          modules = {}
          functions = {}
          Array(declarations).each do |declaration|
            collect_declaration(declaration, types, modules, functions)
          end
          new(types: sorted(types), modules: sorted(modules), functions: sorted(functions))
        end

        private

        def collect_declaration(declaration, types, modules, functions)
          module_name = freeze_string(declaration.name)
          type_names = []
          function_names = []
          Array(declaration.types).each do |type|
            qualified = freeze_string([module_name, type.name].join('.'))
            types[qualified] = type_entry(qualified, module_name, type)
            type_names << qualified
          end
          meta_names = Array(declaration.metas).map do |meta|
            freeze_string([module_name, meta.name].join('.'))
          end
          Array(declaration.functions).each do |function|
            qualified = freeze_string([module_name, function.name].join('.'))
            functions[qualified] = function_entry(qualified, module_name, function)
            function_names << qualified
          end
          modules[module_name] = ModuleEntry.new(
            name: module_name,
            types: type_names.freeze,
            metas: meta_names.freeze,
            functions: function_names.freeze
          )
        end

        def type_entry(qualified, module_name, type)
          TypeEntry.new(
            qualified_name: qualified,
            module_name: module_name,
            name: freeze_string(type.name),
            extends: freeze_string(type.extends),
            requires: freeze_strings(type.requires),
            allows: freeze_strings(type.allows),
            title_mode: freeze_string(type.title_mode)
          )
        end

        def function_entry(qualified, module_name, function)
          params = Array(function.params).map do |param|
            [freeze_string(param.name), freeze_string(param.type)].freeze
          end
          FunctionEntry.new(
            qualified_name: qualified,
            module_name: module_name,
            name: freeze_string(function.name),
            params: params.freeze,
            result: freeze_string(function.result)
          )
        end

        def freeze_string(value)
          return nil if value.nil?

          value.to_s.dup.freeze
        end

        def freeze_strings(values)
          Array(values).map { |value| freeze_string(value) }.freeze
        end

        def sorted(hash)
          hash.keys.sort.each_with_object({}) { |key, out| out[key] = hash[key] }.freeze
        end
      end

      attr_reader :types, :modules, :functions

      def initialize(types:, modules:, functions:)
        @types = types
        @modules = modules
        @functions = functions
        freeze
      end

      def type_names
        @types.keys
      end

      def module_names
        @modules.keys
      end

      def function_names
        @functions.keys
      end

      def type(qualified_name)
        @types[qualified_name.to_s]
      end

      def type?(qualified_name)
        @types.key?(qualified_name.to_s)
      end

      # Resolve a type reference as written in a declaration: a qualified
      # name (`m.section`), or a sibling of the referencing declaration
      # (`section` inside module `m`).
      def resolve(name, module_name = nil)
        return nil if name.nil?

        key = name.to_s
        return @types[key] if @types.key?(key)
        return nil if module_name.nil?

        @types["#{module_name}.#{key}"]
      end

      def module(module_name)
        @modules[module_name.to_s]
      end

      def module?(module_name)
        @modules.key?(module_name.to_s)
      end

      def function(qualified_name)
        @functions[qualified_name.to_s]
      end

      # A deterministic description of a declared type, or nil when the
      # vocabulary does not declare it.
      def describe(qualified_name)
        entry = type(qualified_name)
        return nil if entry.nil?

        parts = []
        parts << "requires: #{entry.requires.join(', ')}" unless entry.requires.empty?
        parts << "allows: #{entry.allows.join(', ')}" unless entry.allows.empty?
        parts << "title: #{entry.title_mode}" if entry.title_mode
        head = "type #{entry.qualified_name}"
        head << " extends #{entry.extends}" if entry.extends
        parts.empty? ? head : "#{head}; #{parts.join('; ')}"
      end
    end
  end
end
