# frozen_string_literal: true

module Ceradoc
  module I18n
    # Aligned mirror-tree validation (i18n M1b, #392).
    #
    # Path convention: an aligned root holds per-language siblings
    # (en/, jp/, ...) whose contents mirror each other. `check_paths`
    # diagnoses violations of the convention on the shared Diagnostic
    # currency; `structure_diff`/`lint` prove two parsed trees are
    # structurally aligned before translation tooling may rely on them.
    #
    # Rule codes: I18N003 structural misalignment (path or tree);
    # I18N001 parity drift — stub for now, the drift detection lands
    # with the M2 transplant stage.
    module Alignment
      LANGUAGE_DIR = /\A[a-z]{2}(?:-[a-zA-Z]{2,8})?\z/

      class << self
        # @param root [String, Pathname] the aligned-tree root directory
        # @param languages [Array<String>, nil] declared languages; nil
        #   accepts whatever language siblings exist
        # @return [Array<Ceradoc::Lint::Diagnostic>] positioned findings
        def check_paths(root, languages: nil)
          root = Pathname.new(root.to_s)
          declared = Array(languages)

          dirs = root.children.select(&:directory?)
          names = dirs.map { |d| d.basename.to_s }
          found = names.grep(LANGUAGE_DIR)
          diagnostics = []

          unless declared.empty?
            (names - declared).each do |extra|
              diagnostics << diagnostic(root.join(extra).to_s,
                                        "directory #{extra.inspect} is not a declared language")
            end
          end

          (declared - found).each do |missing|
            diagnostics << diagnostic(root.join(missing).to_s,
                                      "declared language directory #{missing.inspect} is missing")
          end

          diagnostics
        end

        # Structural alignment of two parsed trees: sections must pair
        # one-to-one, in order, at the same level, under the same
        # titles. Only the skeleton is compared — text parity is I18N001's
        # later concern.
        # @return [Array<Hash>] entries with :path, :reason, :line
        def structure_diff(base, other)
          entries = []
          walk(base, other, [], entries)
          entries
        end

        # @return [Array<Ceradoc::Lint::Diagnostic>] I18N003 findings
        def lint(base, other, anchor_base:, anchor_other: anchor_base)
          structure_diff(base, other).map do |entry|
            anchor = entry[:side] == :other ? anchor_other : anchor_base
            diagnostic(anchor, "structural misalignment at #{entry[:path].join('/')}: #{entry[:reason]}",
                       line: entry[:line])
          end
        end

        private

        def walk(base_node, other_node, path, entries)
          base_sections = sections_of(base_node)
          other_sections = sections_of(other_node)

          if base_sections.size != other_sections.size
            entries << { path: path + ['children'], side: :base,
                         line: base_sections.first&.source_line,
                         reason: "section count differs (#{base_sections.size} vs #{other_sections.size})" }
            return
          end

          base_sections.zip(other_sections).each_with_index do |(b, o), i|
            step = path + [b.title.to_s.empty? ? "section##{i + 1}" : b.title.to_s]
            if b.level != o.level
              entries << { path: step, side: :other, line: o.source_line,
                           reason: "section level differs (#{b.level} vs #{o.level})" }
            elsif b.title != o.title
              entries << { path: step, side: :other, line: o.source_line,
                           reason: "section title differs (#{b.title.inspect} vs #{o.title.inspect})" }
            end
            walk(b, o, step, entries)
          end
        end

        def sections_of(node)
          Array(node.children).select { |c| c.is_a?(CoreModel::StructuralElement) }
        end

        def diagnostic(anchor, message, line: nil)
          Lint::Diagnostic.new(code: 'I18N003', anchor: anchor.to_s, line: line,
                               severity: 'error', message: message)
        end
      end
    end
  end
end
