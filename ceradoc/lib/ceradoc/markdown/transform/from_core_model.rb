# frozen_string_literal: true

module Ceradoc
  module Markdown
    module Transform
      # Native-first adapter for CoreModel -> Markdown format model (#543).
      class FromCoreModel
        class << self
          def transform(core_model)
            return core_model.map { |item| transform(item) } if core_model.is_a?(Array)

            # Pinned-engine degradation — delete with EngineDegradation. The
            # degraded tree feeds the restore pass too, so a citation inside
            # a definition cannot sneak back into the Markdown model.
            degraded = EngineDegradation.apply(core_model)
            result = Native.md_from_core_model(degraded)
            restore_definition_inlines(result, degraded)
            result
          end

          private

          def restore_definition_inlines(md_model, core_model)
            core_lists = collect(core_model, Ceradoc::CoreModel::DefinitionList)
            md_lists = collect(md_model, Ceradoc::Markdown::DefinitionList)
            core_lists.zip(md_lists).each do |core_list, md_list|
              next unless core_list && md_list

              core_items = Array(core_list.items)
              md_terms = Array(md_list.items)
              pos = 0
              core_items.each do |item|
                terms = Array(item.terms)
                terms = [item.term.to_s] if terms.empty?
                term_children = Array(item.term_children)
                definition_children = Array(item.definition_children)
                terms.each do |_term|
                  md_term = md_terms[pos]
                  pos += 1
                  next unless md_term

                  assign_terms = term_children.any? && Array(md_term.text_children).empty?
                  md_term.text_children = term_children.map { |child| convert_child(child) } if assign_terms
                  next if definition_children.empty?

                  first_def = Array(md_term.definitions).first
                  next unless first_def && Array(first_def.inline_content).empty?

                  first_def.inline_content = definition_children.map { |child| convert_child(child) }
                end
              end
            end
          end

          def convert_child(child)
            converted = child.is_a?(String) ? child : Native.md_from_core_model(child)
            # A plain text run reaches this transform as a bare String both
            # ways: a String CoreModel child, and an Inline TextContent node
            # (Native.md_from_core_model parses the engine's JSON string
            # result). text_children/inline_content are declared as
            # Ceradoc::Markdown::Base collections, and a bare String there
            # raises Lutaml::Model::IncorrectModelError on to_json — so the
            # text run is wrapped in the typed Text node (#610).
            return converted unless converted.is_a?(String)

            Ceradoc::Markdown::Text.new(content: converted)
          end

          def collect(node, klass, seen = {}.compare_by_identity, out = [])
            return out unless node.is_a?(Lutaml::Model::Serializable)
            return out if seen[node]

            seen[node] = true
            out << node if node.is_a?(klass)
            node.class.attributes.each_key do |name|
              value = node.public_send(name)
              if value.is_a?(Array)
                value.each { |item| collect(item, klass, seen, out) }
              elsif value.is_a?(Lutaml::Model::Serializable)
                collect(value, klass, seen, out)
              end
            end
            out
          end
        end
      end
    end
  end
end
