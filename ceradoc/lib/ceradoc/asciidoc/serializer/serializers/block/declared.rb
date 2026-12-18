# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Serializer
      module Serializers
        module Block
          # The generic strategy for adoc_block-declared models (#388):
          # render the model's declared line composition, then apply the
          # declared spacing policy. The paragraph trailing-newline
          # contract (semantic "\n\n" vs exact captured newlines,
          # suppressed in single-line mode and at the document's last
          # element) is the one algorithmic residue and lives here as
          # the named :paragraph spacing policy.
          class Declared < Base
            class << self
              # Registration is serializer-side and IDEMPOTENT: every
              # model that declared an adoc_block spec registers here.
              # The model side only stores the spec — a declaration-time
              # registration would autoload this chain mid-walk (the
              # #445 defect class). When this file loads mid-walk
              # (AdocWrap declarations force the serializer chain from
              # the Inline layer) the registry is partial: the partial
              # set registers now, a pending flag is left for
              # DataSerialization.walk!, and its end-of-walk call
              # re-runs this at the only guaranteed-complete point.
              def register_declaring_models!
                Ceradoc::AsciiDoc::Model::DataSerialization::TYPE_TO_CLASS.each_value do |klass|
                  ElementRegistry.register(klass, self) if klass.include?(Ceradoc::AsciiDoc::Model::AdocBlock)
                end
              end
            end

            # A load mid-walk leaves the registry partial: flag
            # DataSerialization.walk! to re-run the (idempotent)
            # registration at the walk's end.
            walk = Ceradoc::AsciiDoc::Model::DataSerialization
            walk.serializer_registration_pending = true unless walk::TYPE_TO_CLASS.frozen?
            register_declaring_models!

            def to_adoc(model, options_or_context = {})
              context = normalize_context(options_or_context)
              spec = model.class.adoc_block_spec
              single_line = spec[:single_line] && model.public_send(spec[:single_line])

              out = +''
              content_line = nil
              spec[:lines].each do |line|
                if line[:render] == :content
                  content_line = line
                  next
                end
                next if single_line && line[:unless_single_line]

                out << render_line(model, line, context)
              end
              out << render_content(model, content_line, context) if content_line

              apply_spacing(spec[:spacing], model, single_line, context, out)
            end

            private

            def render_line(model, line, context)
              return '' unless emit_line?(model, line)

              rendered = render_field(model, line, context)
              text = line.key?(:format) ? format(line[:format], rendered) : rendered
              line.fetch(:newline, true) ? "#{text}\n" : text
            end

            def emit_line?(model, line)
              return true unless line[:when] == :present

              !empty_value?(model.public_send(line[:field]))
            end

            def render_field(model, line, context)
              value = model.public_send(line[:field])
              case line[:render]
              when :child
                serialize_child(value, context)
              when :adoc
                empty_value?(value) ? '' : AdocSerializer.serialize(value, context)
              when :anchor
                gen_anchor(model, context)
              else
                value.to_s
              end
            end

            def empty_value?(value)
              case value
              when nil then true
              when String, Array, Ceradoc::AsciiDoc::Model::AttributeList then value.empty?
              else false
              end
            end

            def render_content(model, line, _context)
              serialize_content(model.public_send(line[:field]))
            end

            # The Anchorable anchor-line contract the Paragraph
            # serializer carried: the anchor renders when both the
            # anchor and the id are present, and an empty rendering
            # emits nothing.
            def gen_anchor(model, context)
              return '' if model.anchor.nil? || model.id.nil? || model.id.empty?

              anchor_str = AdocSerializer.serialize(model.anchor, context)
              anchor_str.empty? ? '' : "#{anchor_str}\n"
            end

            def apply_spacing(policy, model, single_line, context, result)
              return result if policy != :paragraph
              return result if single_line || context.last_element

              if model.trailing_newlines.nil?
                # Semantic mode: default blank-line ending.
                result = "#{result.chomp}\n\n" unless result.end_with?("\n\n")
              else
                # Exact mode: the captured trailing newlines.
                result += model.trailing_newlines
              end
              result
            end
          end
        end
      end
    end
  end
end
