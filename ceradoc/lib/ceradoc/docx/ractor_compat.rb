# frozen_string_literal: true

require 'zip'

module Ceradoc
  module Docx
    # Ractor compatibility shims for the DOCX dependency stack.
    #
    # Uniword 1.7.21 moved its mutable state into Uniword::Context, but
    # two dependency details remain unshareable for a non-main Ractor:
    #
    # * rubyzip defines several Entry/CentralDirectory methods with
    #   define_method Procs, keeps decompressor registrations in a class
    #   ivar, and wraps dirty-marked setters in non-shareable Procs.
    # * Uniword's BooleanValSetter defines `val=` with define_method.
    #
    # Ruby raises Ractor::IsolationError / "defined with an un-shareable
    # Proc in a different Ractor" when a worker calls those methods.
    # Re-express them as ordinary methods (or per-Ractor registries) once
    # in the main Ractor. Rubyzip is third-party and cannot be filed
    # upstream; the Uniword side is tracked upstream.
    module RactorCompat
      ZIP_BUILTIN_DECOMPRESSORS =
        ::Zip::Decompressor.decompressor_classes.dup.freeze

      # The DOCX package's model namespaces, as constant paths so a
      # Uniword release that drops or renames one cannot break this list.
      # Deliberately not the whole of ::Uniword: the walk runs at require
      # time, and loading a format the process never touches is cost and
      # risk for nothing.
      DOCX_MODEL_NAMESPACE_PATHS = [
        %i[Uniword ContentTypes],
        %i[Uniword Properties],
        %i[Uniword SharedTypes],
        %i[Uniword Office],
        %i[Uniword Vml],
        %i[Uniword VmlOffice],
        %i[Uniword VmlWord],
        %i[Uniword Drawingml],
        %i[Uniword WpDrawing],
        %i[Uniword Wordprocessingml],
        %i[Uniword Wordprocessingml2010],
        %i[Uniword Wordprocessingml2013],
        %i[Uniword Wordprocessingml2016],
        %i[Uniword Ooxml Relationships],
        %i[Uniword Ooxml Types]
      ].freeze

      class << self
        def install
          return unless RactorSupport.main_ractor?
          return unless defined?(::Uniword)

          preload_transform
          patch_rubyzip
          patch_uniword_boolean_setters
          patch_uniword_constants
          publish_uniword_models
          nil
        end

        private

        # Ruby 3.3 refuses autoload from a non-main Ractor and the DOCX
        # transform reaches every rule class while it parses. Load the
        # whole namespace here so a worker never autoloads, and a new
        # rule file needs no extra line.
        def preload_transform
          [
            ::Ceradoc::Docx::Transform,
            ::Ceradoc::Docx::Transform::Rules
          ].each do |namespace|
            namespace.constants.each { |name| namespace.const_get(name) }
          end
          nil
        end

        # Publishing a class loads the classes it references, which can
        # make further models publishable — so collect and publish in
        # rounds until nothing new appears.
        def publish_uniword_models
          published = {}.compare_by_identity
          4.times do
            fresh = collect_uniword_models.reject { |model| published[model] }
            break if fresh.empty?

            fresh.each do |model|
              published[model] = true
              publish_model(model)
            end
          end
          nil
        end

        def docx_model_namespaces
          DOCX_MODEL_NAMESPACE_PATHS.filter_map do |path|
            path.reduce(Object) { |mod, name| mod.const_get(name, false) }
          rescue NameError, LoadError
            nil
          end
        end

        # Loading one constant defines its file's siblings as a side
        # effect (Uniword::Wordprocessingml::Compat defines UseFELayout
        # and friends), so a single pass over `constants` misses every
        # class an autoload introduced. Collect to a fixed point instead.
        def collect_uniword_models
          models = {}.compare_by_identity
          4.times do
            before = models.size
            docx_model_namespaces.each { |namespace| walk_namespace(namespace, models) }
            ::Uniword::Ooxml::PartRegistry.loadable.each do |definition|
              model = definition.loader_model
              models[model] = true if model.is_a?(Class)
            end
            break if models.size == before
          end
          models.keys
        end

        # Publication is best-effort: a model the installed dependency set
        # cannot load stays unpublished — its worker Ractor fails when it
        # reaches it, exactly as it would without this walk — but
        # requiring Ceradoc must never fail on its behalf.
        def walk_namespace(namespace, models)
          seen = {}.compare_by_identity
          walk = lambda do |mod|
            next if seen[mod]

            seen[mod] = true
            mod.constants(false).each do |name|
              candidate = begin
                mod.const_get(name, false)
              rescue StandardError
                next
              end
              models[candidate] = true if candidate.is_a?(Class)
              walk.call(candidate) if candidate.is_a?(Module)
            end
          end
          walk.call(namespace)
        end

        def publish_model(model)
          return unless model.is_a?(Class)
          return unless model.public_methods.include?(:publish_ractor_state!)

          model.publish_ractor_state!
        rescue StandardError
          nil
        end

        def patch_uniword_constants
          # Uniword 1.7.21 made Profile::CONFIG_DIR shareable but missed
          # the sibling profile classes and the theme mapping path.
          # Loading them here also guarantees they exist before workers.
          [::Uniword::Docx::Profile::CONFIG_DIR,
           ::Uniword::Docx::SystemProfile::CONFIG_DIR,
           ::Uniword::Docx::LocaleProfile::CONFIG_DIR,
           ::Uniword::Resource::ThemeMappingLoader::MAPPING_PATH].each do |value|
            RactorSupport.shareable_copy(value)
          end
        end

        def patch_rubyzip
          patch_zip_entry
          patch_zip_central_directory
          patch_zip_decompressor
        end

        def patch_zip_entry
          ::Zip::Entry.class_eval do
            remove_method :directory?, :file?, :symlink?

            def directory? = file_type_is?(:directory)
            def file? = file_type_is?(:file)
            def symlink? = file_type_is?(:symlink)
          end
          return unless ::Zip::Entry.method_defined?(:orig_comment=)

          ::Zip::Entry.class_eval do
            remove_method :comment=, :compressed_size=, :external_file_attributes=,
                          :fstype=, :gp_flags=, :name=, :size=, :unix_gid=,
                          :unix_perms=, :unix_uid=

            def comment=(param)
              @dirty = true
              public_send(:orig_comment=, param)
            end

            def compressed_size=(param)
              @dirty = true
              public_send(:orig_compressed_size=, param)
            end

            def external_file_attributes=(param)
              @dirty = true
              public_send(:orig_external_file_attributes=, param)
            end

            def fstype=(param)
              @dirty = true
              public_send(:orig_fstype=, param)
            end

            def gp_flags=(param)
              @dirty = true
              public_send(:orig_gp_flags=, param)
            end

            def name=(param)
              @dirty = true
              public_send(:orig_name=, param)
            end

            def size=(param)
              @dirty = true
              public_send(:orig_size=, param)
            end

            def unix_gid=(param)
              @dirty = true
              public_send(:orig_unix_gid=, param)
            end

            def unix_perms=(param)
              @dirty = true
              public_send(:orig_unix_perms=, param)
            end

            def unix_uid=(param)
              @dirty = true
              public_send(:orig_unix_uid=, param)
            end
          end
        end

        def patch_zip_central_directory
          return unless ::Zip::CentralDirectory.method_defined?(:orig_comment=)

          ::Zip::CentralDirectory.class_eval do
            remove_method :<<, :delete, :comment=

            def <<(param)
              @dirty = true
              public_send(:'orig_<<', param)
            end

            def delete(param)
              @dirty = true
              orig_delete(param)
            end

            def comment=(param)
              @dirty = true
              public_send(:orig_comment=, param)
            end
          end
        end

        def patch_zip_decompressor
          ::Zip::Decompressor.class_eval do
            class << self
              remove_method :decompressor_classes, :register,
                            :find_by_compression_method

              def decompressor_classes
                ::Ceradoc::RactorSupport.fetch(:zip_decompressor_classes) do
                  ::Ceradoc::Docx::RactorCompat::ZIP_BUILTIN_DECOMPRESSORS.dup
                end
              end

              def register(compression_method, decompressor_class)
                decompressor_classes[compression_method] = decompressor_class
              end

              def find_by_compression_method(compression_method)
                decompressor_classes[compression_method]
              end
            end
          end
        end

        def patch_uniword_boolean_setters
          return unless defined?(::Uniword::Properties)

          val_setter = ::Uniword::Properties::BooleanValSetter
          val_setter.singleton_class.remove_method(:included)
          val_setter.module_eval do
            def self.included(base)
              ::Ceradoc::RactorSupport.define_shareable_method(base, :val=) do |value|
                @val = case value
                       when false, 'false' then 'false'
                       when true, 'true' then nil
                       else value
                       end
                value_set_for(:val)
              end
            end
          end
          patch_loaded_boolean_setter_classes(val_setter)
        end

        def patch_loaded_boolean_setter_classes(val_setter)
          ObjectSpace.each_object(Class) do |klass|
            next unless klass.ancestors.include?(val_setter)
            next unless klass.instance_methods(false).include?(:val=)

            RactorSupport.define_shareable_method(klass, :val=) do |value|
              @val = case value
                     when false, 'false' then 'false'
                     when true, 'true' then nil
                     else value
                     end
              value_set_for(:val)
            end
          end
        end
      end
    end
  end
end
