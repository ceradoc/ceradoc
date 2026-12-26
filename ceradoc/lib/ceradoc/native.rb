# frozen_string_literal: true

module Ceradoc
  # Ruby facade over the ceradoc-rs native binding (#543).
  #
  # Two backends implement the same extension surface:
  # - the magnus/rb-sys extension (`CeradocNative`, preferred when built);
  # - a C ABI fallback loaded through Ruby's stdlib Fiddle, backed by the
  #   `ceradoc-rs` cdylib (`libceradoc`).
  #
  # When neither is available `available?` is false and callers keep the
  # pure-Ruby lane. `Engine` is the handle-backed entry point — the
  # compiled artifact and its bindings table live in Rust, addressed
  # from Ruby by an integer handle.
  module Native
    autoload :Layer, "#{__dir__}/native/layer"
    autoload :LayerCatalog, "#{__dir__}/native/layer_catalog"
    autoload :Materializer, "#{__dir__}/native/materializer"
    EXTENSION_PATH = 'ceradoc/native/ceradoc_native'
    FFI_LIBRARY_NAME = 'libceradoc'
    FFI_ENV = 'CERADOC_NATIVE_FFI_LIB'

    # Per-ABI binaries the platform gems ship, keyed by `host_os` pattern,
    # that this gem must never `require`. Each entry is a binary that loads
    # cleanly and then aborts the VM, so no `rescue LoadError` can contain it.
    #
    # Empty today. The darwin 4.1 binary is fixed on our side: the
    # extension's build.rs compiles rb-sys's Ruby 4.1 stable-API shim
    # (`stable_api/compiled.c`, defining `impl_rstring_len`,
    # `impl_rstring_ptr` and the other `impl_*` helpers) into its own
    # static archive and links it beside the rb-sys rlib. The archive
    # member is loaded whenever the rlib does not already define those
    # symbols — which is what happened in the rake-compiler-dock cross
    # build before #679, leaving them undefined under
    # `-Wl,-undefined,dynamic_lookup`. `nm -u` lists no `impl_*` symbol in
    # the built bundle. The map stays so a future (host, ABI) binary that
    # loads and then aborts the VM can be blocked by name without touching
    # the loader.
    UNSAFE_VERSIONED_EXTENSIONS = {}.freeze

    # Fiddle-backed C ABI backend (the FFI fallback tier).
    class Ffi
      def self.library_path
        return ENV.fetch(FFI_ENV) if ENV[FFI_ENV]

        dir = File.expand_path('native', __dir__)
        exts = case RbConfig::CONFIG['host_os']
               when /darwin/ then %w[dylib bundle]
               when /mswin|mingw/ then %w[dll]
               else %w[so]
               end
        candidates = exts.flat_map do |ext|
          [
            File.join(dir, "#{FFI_LIBRARY_NAME}.#{ext}"),
            File.join(dir, "ceradoc.#{ext}")
          ]
        end
        candidates.find { |path| File.exist?(path) }
      end

      def self.available?
        library_path
      end

      def initialize(library_path = nil)
        require 'fiddle'
        @size_t = Fiddle::SIZEOF_SIZE_T
        @unpack = @size_t == 8 ? 'Q<' : 'L<'
        @library_path = library_path || self.class.library_path
        raise LoadError, 'libceradoc C ABI library is not built' unless @library_path

        library = Fiddle.dlopen(@library_path)
        @engine_new = ffi(library, 'ceradoc_engine_new',
                          [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T], Fiddle::TYPE_SIZE_T)
        @engine_free = ffi(library, 'ceradoc_engine_free',
                           [Fiddle::TYPE_SIZE_T], Fiddle::TYPE_INT)
        @engine_count = ffi(library, 'ceradoc_engine_count',
                            [], Fiddle::TYPE_SIZE_T)
        @engine_parse_document = ffi(library, 'ceradoc_engine_parse_document',
                                     [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
                                      Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
                                     Fiddle::TYPE_VOIDP)
        @engine_parse_shape = ffi(library, 'ceradoc_engine_parse_shape',
                                  [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
                                   Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
                                   Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
                                  Fiddle::TYPE_VOIDP)
        @engine_parse_to_core = ffi(library, 'ceradoc_engine_parse_to_core',
                                    [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
                                     Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
                                    Fiddle::TYPE_VOIDP)
        @engine_parse_to_core_rich = ffi(
          library, 'ceradoc_engine_parse_to_core_rich',
          [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
           Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
          Fiddle::TYPE_VOIDP
        )
        @engine_inflate = ffi(library, 'ceradoc_engine_inflate',
                              [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
                               Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
                              Fiddle::TYPE_VOIDP)
        @engine_serialize_core_to_adoc = ffi(
          library, 'ceradoc_engine_serialize_core_to_adoc',
          [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
           Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
          Fiddle::TYPE_VOIDP
        )
        @engine_to_adoc = ffi(library, 'ceradoc_engine_to_adoc',
                              [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
                               Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
                              Fiddle::TYPE_VOIDP)
        @engine_convert_asciidoc_to_markdown = ffi(
          library, 'ceradoc_engine_convert_asciidoc_to_markdown',
          [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
           Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
          Fiddle::TYPE_VOIDP
        )
        # The Selagraph and LaTeX lanes' engine surfaces
        # (ceradoc/ceradoc-rs#31 milestone 2), same handle-in/string-out
        # contract as the AsciiDoc ones above.
        @engine_parse_selagraph_to_core = ffi(
          library, 'ceradoc_engine_parse_selagraph_to_core',
          [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
           Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP
        )
        @engine_to_selagraph = ffi(library, 'ceradoc_engine_to_selagraph',
                                   [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
                                    Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
                                   Fiddle::TYPE_VOIDP)
        @engine_serialize_core_to_selagraph = ffi(
          library, 'ceradoc_engine_serialize_core_to_selagraph',
          [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
           Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP
        )
        @engine_parse_latex_to_core = ffi(
          library, 'ceradoc_engine_parse_latex_to_core',
          [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
           Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP
        )
        @engine_to_latex = ffi(library, 'ceradoc_engine_to_latex',
                               [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
                                Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP],
                               Fiddle::TYPE_VOIDP)
        @engine_serialize_core_to_latex = ffi(
          library, 'ceradoc_engine_serialize_core_to_latex',
          [Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP,
           Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP
        )
        @parse_markdown = ffi(library, 'ceradoc_parse_markdown',
                              [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                               Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @serialize_markdown_model = ffi(library, 'ceradoc_serialize_markdown_model',
                                        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                                         Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @md_to_core = ffi(library, 'ceradoc_md_to_core',
                          [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                           Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @md_from_core = ffi(library, 'ceradoc_md_from_core',
                            [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                             Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @adoc_to_core = ffi(library, 'ceradoc_adoc_transform_value',
                            [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                             Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @adoc_from_core = ffi(library, 'ceradoc_adoc_from_core',
                              [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                               Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @selagraph_to_core = ffi(library, 'ceradoc_selagraph_to_core',
                                 [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                                  Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @selagraph_from_core = ffi(library, 'ceradoc_selagraph_from_core',
                                   [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                                    Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @serialize_selagraph_model = ffi(
          library, 'ceradoc_serialize_selagraph_model',
          [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP
        )
        @latex_to_core = ffi(library, 'ceradoc_latex_to_core',
                             [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                              Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @latex_from_core = ffi(library, 'ceradoc_latex_from_core',
                               [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                                Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @serialize_latex_model = ffi(library, 'ceradoc_serialize_latex_model',
                                     [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                                      Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @needs_provides = ffi(library, 'ceradoc_needs_provides',
                              [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                               Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @node_needs_provides = ffi(library, 'ceradoc_node_needs_provides',
                                   [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                                    Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        @compile_artifact = ffi(library, 'ceradoc_compile_artifact',
                                [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                                 Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T,
                                 Fiddle::TYPE_VOIDP],
                                Fiddle::TYPE_VOIDP)
        @string_free = ffi(library, 'ceradoc_string_free',
                           [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T], Fiddle::TYPE_VOID)
        @last_error = ffi(library, 'ceradoc_last_error', [], Fiddle::TYPE_VOIDP)
      end

      def register_engine(artifact_json)
        handle = @engine_new.call(artifact_json, bytesize(artifact_json))
        raise last_error_message if handle.zero?

        handle
      end

      def release_engine(handle)
        @engine_free.call(handle) != 0
      end

      def engine_count
        @engine_count.call
      end

      def engine_parse_document(handle, input)
        output(@engine_parse_document,
               [handle, input, bytesize(input), out_len])
      end

      def engine_parse_shape(handle, entry, input)
        output(@engine_parse_shape,
               [handle, entry, bytesize(entry), input, bytesize(input), out_len])
      end

      def engine_parse_to_core(handle, input)
        output(@engine_parse_to_core,
               [handle, input, bytesize(input), out_len])
      end

      def engine_parse_to_core_rich(handle, input)
        output(@engine_parse_to_core_rich,
               [handle, input, bytesize(input), out_len])
      end

      def engine_inflate(handle, raw_json)
        output(@engine_inflate,
               [handle, raw_json, bytesize(raw_json), out_len])
      end

      def engine_to_adoc(handle, input)
        output(@engine_to_adoc, [handle, input, bytesize(input), out_len])
      end

      def engine_serialize_core_to_adoc(handle, core_json)
        output(@engine_serialize_core_to_adoc,
               [handle, core_json, bytesize(core_json), out_len])
      end

      def engine_convert_asciidoc_to_markdown(handle, input)
        output(@engine_convert_asciidoc_to_markdown,
               [handle, input, bytesize(input), out_len])
      end

      def engine_parse_selagraph_to_core(handle, input)
        output(@engine_parse_selagraph_to_core,
               [handle, input, bytesize(input), out_len])
      end

      def engine_to_selagraph(handle, input)
        output(@engine_to_selagraph, [handle, input, bytesize(input), out_len])
      end

      def engine_serialize_core_to_selagraph(handle, core_json)
        output(@engine_serialize_core_to_selagraph,
               [handle, core_json, bytesize(core_json), out_len])
      end

      def engine_parse_latex_to_core(handle, input)
        output(@engine_parse_latex_to_core, [handle, input, bytesize(input), out_len])
      end

      def engine_to_latex(handle, input)
        output(@engine_to_latex, [handle, input, bytesize(input), out_len])
      end

      def engine_serialize_core_to_latex(handle, core_json)
        output(@engine_serialize_core_to_latex,
               [handle, core_json, bytesize(core_json), out_len])
      end

      def parse_document(artifact_json, input)
        with_engine(artifact_json) { |handle| engine_parse_document(handle, input) }
      end

      def parse_to_core(artifact_json, input)
        with_engine(artifact_json) { |handle| engine_parse_to_core(handle, input) }
      end

      def to_adoc(artifact_json, input)
        with_engine(artifact_json) { |handle| engine_to_adoc(handle, input) }
      end

      def serialize_core_to_adoc(artifact_json, core_json)
        with_engine(artifact_json) do |handle|
          engine_serialize_core_to_adoc(handle, core_json)
        end
      end

      def convert_asciidoc_to_markdown(artifact_json, input)
        with_engine(artifact_json) do |handle|
          engine_convert_asciidoc_to_markdown(handle, input)
        end
      end

      def parse_shape(artifact_json, entry, input)
        with_engine(artifact_json) { |handle| engine_parse_shape(handle, entry, input) }
      end

      def parse_markdown(input)
        output(@parse_markdown, [input, bytesize(input), out_len])
      end

      def serialize_markdown_model(format_model_json)
        output(@serialize_markdown_model,
               [format_model_json, bytesize(format_model_json), out_len])
      end

      def md_to_core(format_model_json)
        output(@md_to_core, [format_model_json, bytesize(format_model_json), out_len])
      end

      def md_from_core(core_json)
        output(@md_from_core, [core_json, bytesize(core_json), out_len])
      end

      def adoc_to_core(format_model_json)
        output(@adoc_to_core, [format_model_json, bytesize(format_model_json), out_len])
      end

      def adoc_from_core(core_json)
        output(@adoc_from_core, [core_json, bytesize(core_json), out_len])
      end

      def selagraph_to_core(format_model_json)
        output(@selagraph_to_core,
               [format_model_json, bytesize(format_model_json), out_len])
      end

      def selagraph_from_core(core_json)
        output(@selagraph_from_core, [core_json, bytesize(core_json), out_len])
      end

      def serialize_selagraph_model(format_model_json)
        output(@serialize_selagraph_model,
               [format_model_json, bytesize(format_model_json), out_len])
      end

      def latex_to_core(format_model_json)
        output(@latex_to_core, [format_model_json, bytesize(format_model_json), out_len])
      end

      def latex_from_core(core_json)
        output(@latex_from_core, [core_json, bytesize(core_json), out_len])
      end

      def serialize_latex_model(format_model_json)
        output(@serialize_latex_model,
               [format_model_json, bytesize(format_model_json), out_len])
      end

      def needs_provides(core_json)
        output(@needs_provides, [core_json, bytesize(core_json), out_len])
      end

      def node_needs_provides(node_json)
        output(@node_needs_provides, [node_json, bytesize(node_json), out_len])
      end

      def compile_artifact(source, bindings_json = nil)
        args = [source, bytesize(source)]
        if bindings_json
          args.push(bindings_json, bytesize(bindings_json))
        else
          args.push(Fiddle::NULL, 0)
        end
        args << out_len
        output(@compile_artifact, args)
      end

      private

      def ffi(library, name, args, ret)
        Fiddle::Function.new(library[name], args, ret)
      end

      def with_engine(artifact_json)
        handle = register_engine(artifact_json)
        yield handle
      ensure
        release_engine(handle) if handle&.positive?
      end

      def bytesize(text)
        text.to_s.bytesize
      end

      def out_len
        Fiddle::Pointer.malloc(@size_t)
      end

      def output(function, args)
        length_ptr = args.pop
        result = function.call(*args, length_ptr)
        length = length_ptr[0, @size_t].unpack1(@unpack)
        pointer = result.is_a?(Fiddle::Pointer) ? result : Fiddle::Pointer.new(result)
        raise last_error_message if pointer.null?

        begin
          pointer[0, length].force_encoding(Encoding::UTF_8)
        ensure
          @string_free.call(pointer, length)
        end
      end

      def last_error_message
        pointer = @last_error.call
        pointer = Fiddle::Pointer.new(pointer) unless pointer.is_a?(Fiddle::Pointer)
        message = pointer.to_s
        RuntimeError.new(message.empty? ? 'ceradoc native call failed' : message)
      end
    end

    class << self
      # Load the extension on the main Ractor at require time so worker
      # Ractors find the shareable extension module without issuing a
      # require themselves (unavailable off the main Ractor on Ruby 3.3).
      def preload
        extension if RactorSupport.main_ractor?
        nil
      rescue StandardError
        nil
      end

      # The extension is resolved per Ractor: the magnus module is
      # shareable, a Fiddle Ffi handle is not.
      def extension
        RactorSupport.fetch(:native_extension) do
          case ENV.fetch('CERADOC_NATIVE_BACKEND', nil)
          when 'ffi' then load_ffi
          when 'magnus' then load_magnus
          else load_magnus || load_ffi
          end
        end
      end

      def available?
        !extension.nil?
      end

      # The `require` candidates for the magnus extension, most specific
      # first. The per-ABI platform-gem binary is first unless
      # {unsafe_versioned_extension?} excludes it for this host.
      def extension_candidates(ruby_version = abi_version,
                               host_os = RbConfig::CONFIG['host_os'])
        candidates = []
        candidates << "ceradoc/#{ruby_version}/ceradoc_native" unless unsafe_versioned_extension?(ruby_version, host_os)
        candidates << 'ceradoc/ceradoc_native'
        candidates << EXTENSION_PATH
        candidates
      end

      # Whether the per-ABI binary shipped for `ruby_version` is one of
      # {UNSAFE_VERSIONED_EXTENSIONS} on `host_os` — true means it must not
      # be loaded, whatever its file name suggests.
      def unsafe_versioned_extension?(ruby_version = abi_version,
                                      host_os = RbConfig::CONFIG['host_os'])
        UNSAFE_VERSIONED_EXTENSIONS.any? do |os_pattern, versions|
          host_os =~ os_pattern && versions.include?(ruby_version)
        end
      end

      # The major.minor ABI directory the platform gems key their binaries
      # by (`lib/ceradoc/<major.minor>/`).
      def abi_version
        RUBY_VERSION.split('.').take(2).join('.')
      end

      def parse_document(artifact_json, input, model_class = nil)
        json = extension!.parse_document(artifact_json, input)
        model_class ? model_class.from_json(json) : json
      end

      def parse_document_model(artifact_json, input, layer: 'adoc')
        Materializer.from_json(layer, extension!.parse_document(artifact_json, input))
      end

      def parse_to_core(artifact_json, input)
        extension!.parse_to_core(artifact_json, input)
      end

      def parse_to_core_model(artifact_json, input)
        Materializer.from_json('core', parse_to_core(artifact_json, input))
      end

      CONVERTERS = {
        %i[asciidoc markdown].freeze => :convert_asciidoc_to_markdown,
        %i[adoc markdown].freeze => :convert_asciidoc_to_markdown,
        %i[markdown asciidoc].freeze => :convert_markdown_to_asciidoc,
        %i[markdown adoc].freeze => :convert_markdown_to_asciidoc,
        %i[asciidoc asciidoc].freeze => :to_adoc,
        %i[adoc adoc].freeze => :to_adoc
      }.freeze

      # Bytes-in -> bytes-out conversion fast path (#543): the engine
      # parses, transforms and serializes the document in Rust with no
      # Ruby model objects materialized. Returns nil when the pair is not
      # supported by the native converter.
      def convert(text, from:, to:, artifact_json: nil)
        target = CONVERTERS[[from.to_sym, to.to_sym]]
        return nil unless target
        return nil if ENV['CERADOC_NATIVE'] == '0'
        return nil unless available?

        artifact = artifact_json || shared_artifact_json
        engine = (convert_engines[artifact] ||= Engine.new(artifact))
        engine.public_send(target, text)
      end

      # Handles are per Ractor: an engine never crosses a Ractor boundary.
      def convert_engines
        RactorSupport.fetch(:native_convert_engines) { {} }
      end

      def shared_artifact_json
        RactorSupport.fetch(:native_shared_artifact_json) do
          File.read(File.expand_path('../../grammar/ceradoc-adoc.artifact.json', __dir__)).freeze
        end
      end

      def to_adoc(artifact_json, input)
        extension!.to_adoc(artifact_json, input)
      end

      def serialize_core_to_adoc(artifact_json, core_json)
        extension!.serialize_core_to_adoc(artifact_json, core_json)
      end

      def convert_asciidoc_to_markdown(artifact_json, input)
        extension!.convert_asciidoc_to_markdown(artifact_json, input)
      end

      def parse_shape(artifact_json, entry, input)
        extension!.parse_shape(artifact_json, entry, input)
      end

      def compile_artifact(source, bindings_json = nil)
        extension!.compile_artifact(source, bindings_json)
      end

      def parse_markdown(input)
        extension!.parse_markdown(input)
      end

      # Model-returning API: callers receive materialized Ruby models
      # instead of wire JSON strings.
      def parse_markdown_model(input)
        Materializer.from_json('md', parse_markdown(input))
      end

      def md_to_core_model(format_model)
        json = format_model.is_a?(String) ? format_model : format_model.to_json
        Materializer.from_json('core', md_to_core(json))
      end

      def md_from_core_model(core_model)
        json = core_model.is_a?(String) ? core_model : core_model.to_json
        raw = md_from_core(json)
        # Inline TextContent transforms to a bare Markdown text run.
        return JSON.parse(raw) if raw.lstrip.start_with?('"')

        Materializer.from_json('md', raw)
      end

      def serialize_markdown_document(document)
        json = document.is_a?(String) ? document : document.to_json
        serialize_markdown_model(json)
      end

      def serialize_markdown_model(format_model_json)
        extension!.serialize_markdown_model(format_model_json)
      end

      def md_to_core(format_model_json)
        extension!.md_to_core(format_model_json)
      end

      def md_from_core(core_json)
        extension!.md_from_core(core_json)
      end

      def adoc_to_core(format_model_json)
        extension!.adoc_to_core(format_model_json)
      end

      def adoc_from_core(core_json)
        extension!.adoc_from_core(core_json)
      end

      # The Selagraph and LaTeX hub surfaces (ceradoc/ceradoc-rs#31
      # milestone 2). Both directions take and return wire JSON, the same
      # contract the AsciiDoc and Markdown entry points keep.
      def selagraph_to_core(format_model_json)
        extension!.selagraph_to_core(format_model_json)
      end

      def selagraph_from_core(core_json)
        extension!.selagraph_from_core(core_json)
      end

      def serialize_selagraph_model(format_model_json)
        extension!.serialize_selagraph_model(format_model_json)
      end

      def latex_to_core(format_model_json)
        extension!.latex_to_core(format_model_json)
      end

      def latex_from_core(core_json)
        extension!.latex_from_core(core_json)
      end

      def serialize_latex_model(format_model_json)
        extension!.serialize_latex_model(format_model_json)
      end

      def adoc_to_core_model(format_model)
        json = format_model.is_a?(String) ? format_model : format_model.to_json
        Materializer.from_json('core', adoc_to_core(json))
      end

      def adoc_from_core_model(core_model)
        json = core_model.is_a?(String) ? core_model : core_model.to_json
        Materializer.from_json('adoc', adoc_from_core(json))
      end

      def needs_provides(core_json)
        extension!.needs_provides(core_json)
      end

      def node_needs_provides(node_json)
        extension!.node_needs_provides(node_json)
      end

      def release_engine(handle)
        extension!.release_engine(handle)
      end

      def engine_count
        extension!.engine_count
      end

      private

      # Extension load order:
      # 1. per-Ruby-version binary from a precompiled platform gem
      #    (lib/ceradoc/<ruby>/ceradoc_native.*);
      # 2. the `rake compile` output (lib/ceradoc/ceradoc_native.*);
      # 3. the legacy in-tree install path (lib/ceradoc/native/).
      #
      # Tier 1 is skipped for the (host, ABI) pairs in
      # {UNSAFE_VERSIONED_EXTENSIONS}: those binaries load, and then abort
      # the whole VM on first use. `rescue LoadError` below cannot contain
      # that, so they must never be required at all.
      #
      # Load the magnus extension from the main Ractor. On Ruby 3.3
      # RubyGems' Kernel#require cannot run off the main Ractor
      # (RUBYGEMS_ACTIVATION_MONITOR is not shareable); once the
      # extension is loaded its module is a shareable global, so a
      # worker Ractor only needs to find the constant.
      def load_magnus
        return ::CeradocNative if defined?(::CeradocNative)
        return nil unless RactorSupport.main_ractor?

        extension_candidates.each do |path|
          require path
          return ::CeradocNative
        rescue LoadError
          next
        end
        nil
      end

      def load_ffi
        require 'fiddle' unless defined?(::Fiddle)
        Ffi.new
      rescue LoadError
        nil
      end

      def extension!
        extension || raise(LoadError, 'ceradoc native extension is not built')
      end
    end

    # Handle-backed engine: one compiled artifact loaded in Rust, reused
    # across parses through an integer handle.
    class Engine
      class << self
        # One handle per artifact path per Ractor (used by the default
        # AsciiDoc parse lane). The handle lives for the Ractor's lifetime.
        def shared(artifact_path)
          engines = RactorSupport.fetch(:native_shared_engines) { {} }
          engines[artifact_path] ||= new(File.read(artifact_path))
        end
      end

      def initialize(artifact_json)
        ext = Native.extension
        raise LoadError, 'ceradoc native extension is not built' unless ext

        @extension = ext
        @handle = ext.register_engine(artifact_json)
      end

      attr_reader :handle

      def parse_document(input, model_class = nil)
        json = @extension.engine_parse_document(open_handle!, input)
        model_class ? model_class.from_json(json) : json
      end

      def parse_document_model(input, layer: 'adoc')
        Materializer.from_json(layer, @extension.engine_parse_document(open_handle!, input))
      end

      def parse_to_core(input)
        @extension.engine_parse_to_core(open_handle!, input)
      end

      def parse_to_core_rich(input)
        @extension.engine_parse_to_core_rich(open_handle!, input)
      end

      def parse_to_core_model(input)
        Materializer.from_json('core', parse_to_core(input))
      end

      def parse_to_core_rich_model(input)
        Materializer.from_json('core', parse_to_core_rich(input))
      end

      def to_adoc(input)
        @extension.engine_to_adoc(open_handle!, input)
      end

      def serialize_core_to_adoc(core_json)
        @extension.engine_serialize_core_to_adoc(open_handle!, core_json)
      end

      def convert_asciidoc_to_markdown(input)
        @extension.engine_convert_asciidoc_to_markdown(open_handle!, input)
      end

      def convert_markdown_to_asciidoc(input)
        core_json = Native.md_to_core(Native.parse_markdown(input))
        serialize_core_to_adoc(core_json)
      end

      # The Selagraph and LaTeX lanes' hub surfaces (ceradoc/ceradoc-rs#31
      # milestone 2). Both take the engine's own artifact, so a Selagraph
      # document goes through the Selagraph grammar.
      def parse_selagraph_to_core(input)
        @extension.engine_parse_selagraph_to_core(open_handle!, input)
      end

      def to_selagraph(input)
        @extension.engine_to_selagraph(open_handle!, input)
      end

      def serialize_core_to_selagraph(core_json)
        @extension.engine_serialize_core_to_selagraph(open_handle!, core_json)
      end

      def parse_latex_to_core(input)
        @extension.engine_parse_latex_to_core(open_handle!, input)
      end

      def to_latex(input)
        @extension.engine_to_latex(open_handle!, input)
      end

      def serialize_core_to_latex(core_json)
        @extension.engine_serialize_core_to_latex(open_handle!, core_json)
      end

      def parse_shape(entry, input)
        @extension.engine_parse_shape(open_handle!, entry, input)
      end

      def inflate(raw_json)
        @extension.engine_inflate(open_handle!, raw_json)
      end

      def close
        handle = @handle
        return false unless handle

        @handle = nil
        @extension.release_engine(handle)
      end

      private

      def open_handle!
        @handle || raise('engine handle is closed')
      end
    end
  end
end
