# frozen_string_literal: true

module Ceradoc
  module Html
    module Converters
      CONVERTERS = {
        Base: 'ceradoc/html/converters/base',
        Markup: 'ceradoc/html/converters/markup',
        A: 'ceradoc/html/converters/a',
        Aside: 'ceradoc/html/converters/aside',
        Audio: 'ceradoc/html/converters/audio',
        Blockquote: 'ceradoc/html/converters/blockquote',
        Br: 'ceradoc/html/converters/br',
        Bypass: 'ceradoc/html/converters/bypass',
        Code: 'ceradoc/html/converters/code',
        Div: 'ceradoc/html/converters/div',
        Dl: 'ceradoc/html/converters/dl',
        Skip: 'ceradoc/html/converters/drop',
        Em: 'ceradoc/html/converters/em',
        Figure: 'ceradoc/html/converters/figure',
        H: 'ceradoc/html/converters/h',
        Head: 'ceradoc/html/converters/head',
        Hr: 'ceradoc/html/converters/hr',
        Img: 'ceradoc/html/converters/img',
        Li: 'ceradoc/html/converters/li',
        Mark: 'ceradoc/html/converters/mark',
        Math: 'ceradoc/html/converters/math',
        MediaBase: 'ceradoc/html/converters/media_base',
        Ol: 'ceradoc/html/converters/ol',
        P: 'ceradoc/html/converters/p',
        PassThrough: 'ceradoc/html/converters/pass_through',
        PositionalFormatting: 'ceradoc/html/converters/positional_formatting',
        Pre: 'ceradoc/html/converters/pre',
        Q: 'ceradoc/html/converters/q',
        Strong: 'ceradoc/html/converters/strong',
        Sup: 'ceradoc/html/converters/sup',
        Sub: 'ceradoc/html/converters/sub',
        Table: 'ceradoc/html/converters/table',
        Td: 'ceradoc/html/converters/td',
        Text: 'ceradoc/html/converters/text',
        Tr: 'ceradoc/html/converters/tr',
        Video: 'ceradoc/html/converters/video'
      }.freeze
      private_constant :CONVERTERS

      CONVERTERS.each do |name, path|
        autoload name, path
      end

      # Built-in tag → converter class declaration. Populated while the
      # built-in converter files load in the main Ractor, then frozen so a
      # worker can instantiate its own converter when the main Ractor loaded
      # the files first. A worker that loads a converter file itself
      # registers into its own per-Ractor registry instead.
      BUILTIN_CONVERTER_CLASSES = {} # rubocop:disable Style/MutableConstant -- frozen after built-in load

      def self.register(tag_name, converter)
        RactorSupport.fetch(:html_converters) { {} }[tag_name.to_sym] = converter
        return unless RactorSupport.main_ractor?
        return if BUILTIN_CONVERTER_CLASSES.frozen?

        BUILTIN_CONVERTER_CLASSES[tag_name.to_sym] = converter.class
      end

      def self.unregister(tag_name)
        RactorSupport.fetch(:html_converters) { {} }.delete(tag_name.to_sym)
      end

      def self.ensure_converters_loaded
        loaded = RactorSupport.fetch(:html_converters_loaded, false)
        return if loaded

        RactorSupport.store(:html_converters_loaded, true)
        CONVERTERS.each_key { |name| const_get(name) }
        BUILTIN_CONVERTER_CLASSES.freeze if RactorSupport.main_ractor?
      end

      def self.lookup(tag_name)
        ensure_converters_loaded
        key = tag_name.to_sym
        registry = RactorSupport.fetch(:html_converters) { {} }
        return registry[key] if registry.key?(key)

        if BUILTIN_CONVERTER_CLASSES.frozen?
          klass = BUILTIN_CONVERTER_CLASSES[key]
          return klass.new if klass
        end

        default_converter(tag_name)
      end

      def self.process_ceradoc(node, state)
        node = node.to_a if node.is_a? Leptris::XML::NodeSet
        return node.map { |i| process_ceradoc(i, state) } if node.is_a? Array

        plugins = state[:plugin_instances] || {}
        process = proc { lookup(node.name).to_ceradoc(node, state) }
        plugins.each do |i|
          prev_process = process
          process = proc { i.html_tree_run_hooks(node, state, &prev_process) }
        end
        process.call(node, state)
      end

      def self.default_converter(tag_name)
        case Html.input_config.unknown_tags.to_sym
        when :pass_through
          PassThrough.new
        when :drop
          Skip.new
        when :bypass
          Bypass.new
        when :raise
          raise Errors::UnknownTagError, "unknown tag: #{tag_name}"
        else
          raise Errors::InvalidConfigurationError,
                "unknown value #{Html.input_config.unknown_tags.inspect} " \
                'for Ceradoc::Html.input_config.unknown_tags'
        end
      end

      # Publish the built-in converter classes as global read-only content
      # from the main Ractor. A worker reads the frozen class map and
      # instantiates its own stateless converter; it never depends on a
      # main-Ractor converter instance or on running autoload in a worker.
      ensure_converters_loaded if RactorSupport.main_ractor?
    end
  end
end
