# frozen_string_literal: true

module Ceradoc
  module I18n
    # QA lint seed (i18n M2, #393): preservation checks over an aligned
    # unit pair, emitted on the shared Diagnostic currency.
    #
    # I18N010 — numbers and cross-reference targets present in the
    # source unit text must survive translation.
    # I18N011 — the inline skeleton (format types, in order, at depth)
    # must match between source and translation.
    module QaLint
      NUMBER = /\d+(?:[.,]\d+)*/
      REFERENCE = /\A(?:[a-z0-9_.-]+)\z/

      class << self
        # @return [Array<Ceradoc::Lint::Diagnostic>]
        def check_unit(source_text:, translated_text:, source_children: [], translated_children: [],
                       anchor: 'translation-unit')
          diagnostics = []
          diagnostics.concat(check_numbers(source_text, translated_text, anchor))
          diagnostics.concat(check_references(source_children, translated_children, anchor))
          diagnostics.concat(check_tag_order(source_children, translated_children, anchor))
          diagnostics
        end

        private

        def check_numbers(source, translated, anchor)
          missing = source.scan(NUMBER) - translated.scan(NUMBER)
          missing.uniq.map do |number|
            diagnostic('I18N010', anchor, "number #{number} lost in translation")
          end
        end

        def check_references(source_children, translated_children, anchor)
          source_refs = inline_targets(source_children)
          translated_refs = inline_targets(translated_children)
          (source_refs - translated_refs).map do |target|
            diagnostic('I18N010', anchor, "cross-reference target #{target} lost in translation")
          end
        end

        def check_tag_order(source_children, translated_children, anchor)
          return [] if skeleton(source_children) == skeleton(translated_children)

          [diagnostic('I18N011', anchor, 'inline tag order or depth differs from the source')]
        end

        def skeleton(children)
          Array(children).map { |c| c.is_a?(CoreModel::InlineElement) ? c.format_type : nil }.compact
        end

        def inline_targets(children)
          Array(children)
            .select { |c| c.is_a?(CoreModel::LinkElement) || c.is_a?(CoreModel::CrossReferenceElement) }
            .map(&:target)
            .grep(REFERENCE)
        end

        def diagnostic(code, anchor, message)
          Lint::Diagnostic.new(code: code, anchor: anchor, severity: 'error', message: message)
        end
      end
    end
  end
end
