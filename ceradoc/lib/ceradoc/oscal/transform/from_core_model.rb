# frozen_string_literal: true

module Ceradoc
  module Oscal
    module Transform
      # Projects a CoreModel document into an OSCAL catalog model.
      class FromCoreModel
        DEFAULT_OSCAL_VERSION = '1.0.0'

        class << self
          def transform(document, **)
            new(**).transform(document)
          end
        end

        def initialize(**options)
          @options = options
          @id_counters = Hash.new(0)
        end

        def transform(node, **context)
          return Array(node).filter_map { |item| transform(item, **context) } if node.is_a?(Array)

          hook = node && Correspondence.from_core(node.class)
          raise ArgumentError, "Unsupported CoreModel node for OSCAL: #{node.class}" unless hook

          public_send(hook, node, **context)
        end

        # Correspondence hooks

        def project_document(document, **_context)
          Catalog.new(
            uuid: catalog_uuid(document),
            metadata: build_metadata(document),
            groups: direct_sections(document).map { |section| transform(section, role: :group) }
          )
        end

        def project_section(section, role: :group)
          case role
          when :group then build_group(section)
          when :control then build_control(section)
          when :part then build_part(section)
          else raise ArgumentError, "Unknown OSCAL section role: #{role.inspect}"
          end
        end

        def project_definition_list(list, **_context)
          Array(list.items).filter_map { |item| build_property(item) }
        end

        def project_block(block, **_context)
          text = block.flat_text
          text = block.content if text.nil? || text.empty?
          text.to_s
        end

        def project_list_block(list, **_context)
          Array(list.items).filter_map do |item|
            text = item.content.to_s
            text = item.flat_text.to_s if text.empty?
            text
          end.join("\n")
        end

        def project_list_item(item, **_context)
          text = item.content.to_s
          text = item.flat_text.to_s if text.empty?
          nested = item.nested_list ? "\n#{project_list_block(item.nested_list)}" : ''
          "#{text}#{nested}"
        end

        def project_table(table, **_context)
          Array(table.rows).map do |row|
            Array(row.cells).map do |cell|
              value = cell.content.to_s
              value = cell.flat_text.to_s if value.empty?
              value
            end.join(' | ')
          end.join("\n")
        end

        def project_text_content(text, **_context)
          text.text.to_s
        end

        private

        def build_group(section)
          id = node_id(section, 'group')
          Group.new(
            id: id,
            title: section_title(section) || id,
            props: props_for(section),
            controls: direct_sections(section).map { |child| transform(child, role: :control) }
          )
        end

        def build_control(section)
          id = node_id(section, 'control')
          Control.new(
            id: id,
            title: section_title(section),
            props: props_for(section),
            parts: direct_sections(section).map { |child| transform(child, role: :part) }
          )
        end

        def build_part(section)
          id = node_id(section, 'part')
          Part.new(
            id: id,
            name: section_title(section) || id,
            prose: prose_for(section),
            props: props_for(section),
            parts: direct_sections(section).map { |child| transform(child, role: :part) }
          )
        end

        def props_for(section)
          direct_children(section)
            .select { |child| child.is_a?(Ceradoc::CoreModel::DefinitionList) }
            .flat_map { |list| transform(list) }
        end

        def build_property(item)
          term = Array(item.terms).find { |value| !value.to_s.empty? } || item.term
          name = term.to_s.strip.downcase
          return nil if name.empty?

          value = Array(item.definitions).map(&:to_s).join(' ')
          Property.new(name: name, value: value)
        end

        def prose_for(section)
          blocks = direct_children(section).select { |child| prose_block?(child) }
          text = blocks.filter_map { |block| transform(block).to_s }
                       .reject(&:empty?)
                       .join("\n\n")
          text.empty? ? nil : text
        end

        def prose_block?(child)
          child.is_a?(Ceradoc::CoreModel::Block) ||
            child.is_a?(Ceradoc::CoreModel::ListBlock) ||
            child.is_a?(Ceradoc::CoreModel::Table)
        end

        def build_metadata(document)
          attrs = document.attributes
          Metadata.new(
            title: document_title(document),
            published: metadata_value(attrs, 'published'),
            last_modified: metadata_value(attrs, 'last-modified', 'last_modified'),
            version: metadata_value(attrs, 'version'),
            oscal_version: metadata_value(attrs, 'oscal-version', 'oscal_version') || DEFAULT_OSCAL_VERSION,
            remarks: metadata_value(attrs, 'remarks')
          )
        end

        def document_title(document)
          title = document.title.to_s
          return title unless title.empty?

          metadata_value(document.attributes, 'title', 'doctitle') || ''
        end

        def metadata_value(attrs, *keys)
          return nil unless attrs

          key = keys.find { |candidate| attrs.key?(candidate) }
          return nil unless key

          unquote(attrs[key].to_s)
        end

        def unquote(value)
          stripped = value.strip
          if stripped.length >= 2 &&
             ((stripped.start_with?("'") && stripped.end_with?("'")) ||
              (stripped.start_with?('"') && stripped.end_with?('"')))
            stripped[1..-2]
          else
            stripped
          end
        end

        def catalog_uuid(document)
          explicit = @options[:uuid] || metadata_value(document.attributes, 'uuid')
          return explicit if explicit && !explicit.empty?

          seed = "#{document.title}:#{document.to_json}"
          hex = Digest::SHA256.hexdigest(seed)[0, 32]
          hex[12] = '5'
          hex[16] = %w[8 9 a b][hex[16].to_i(16) % 4]
          "#{hex[0, 8]}-#{hex[8, 4]}-#{hex[12, 4]}-#{hex[16, 4]}-#{hex[20, 12]}"
        end

        def section_title(section)
          title = section.title.to_s
          title.empty? ? nil : title
        end

        def node_id(node, prefix)
          explicit = node.id.to_s.strip
          return explicit unless explicit.empty?

          @id_counters[prefix] += 1
          "#{prefix}_#{@id_counters[prefix]}"
        end

        def direct_sections(node)
          direct_children(node).select { |child| child.is_a?(Ceradoc::CoreModel::SectionElement) }
        end

        def direct_children(node)
          Array(node.children)
        end
      end
    end
  end
end
