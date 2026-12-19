# frozen_string_literal: true

module Ceradoc
  # Ruby facade over the ceradoc-rs native extension (#543).
  #
  # The extension is optional: when it is not built (or the engine does
  # not support the current platform) `available?` is false and callers
  # keep using the pure-Ruby lane. The shadow lane compares the native
  # parse against the Ruby parse over the sealed vectors; `Engine` is the
  # handle-backed entry point — the compiled artifact and its bindings
  # table live in Rust, addressed from Ruby by an integer handle.
  module Native
    EXTENSION_PATH = 'ceradoc/native/ceradoc_native'

    class << self
      def extension
        return @extension if defined?(@extension)

        @extension = begin
          require EXTENSION_PATH
          ::CeradocNative
        rescue LoadError
          nil
        end
      end

      def available?
        !extension.nil?
      end

      def parse_document(artifact_json, input, model_class = nil)
        json = extension!.parse_document(artifact_json, input)
        model_class ? model_class.from_json(json) : json
      end

      def parse_shape(artifact_json, entry, input)
        extension!.parse_shape(artifact_json, entry, input)
      end

      def compile_artifact(source, bindings_json = nil)
        extension!.compile_artifact(source, bindings_json)
      end

      def release_engine(handle)
        extension!.release_engine(handle)
      end

      def engine_count
        extension!.engine_count
      end

      private

      def extension!
        extension || raise(LoadError, 'ceradoc native extension is not built')
      end
    end

    # Handle-backed engine: one compiled artifact loaded in Rust, reused
    # across parses through an integer handle.
    class Engine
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
