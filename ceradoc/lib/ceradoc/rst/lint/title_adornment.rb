# frozen_string_literal: true

module Ceradoc
  module Rst
    module Lint
      # RST003 — a section's title adornment must be its own: one adornment
      # per level, and never the document title's. Severity: warning
      # (docutils accepts the document but the outline is ambiguous, and a
      # section styled like the document title cannot be told apart from it).
      #
      # The parser assigns each section its level from the order its adornment
      # style first appears, so a "section level skips" rule is structurally
      # unobservable here (the same note the AsciiDoc rule set makes about
      # list depth) — the observable half of the title-style invariant is the
      # one this rule checks.
      #
      # The title underline's LENGTH is not a lint either: the canonical
      # serializer re-derives every underline from the title it sits under, so
      # a short underline is fixed by `ceradoc fmt`, not reported.
      class TitleAdornment < Ceradoc::Lint::Rule
        rule_id 'RST003'
        applies_to :rst

        SEVERITY = 'warning'

        def check(document, path)
          sections = sections(document)

          reused_title(sections, document.title&.adornment.to_s, path) +
            mixed_levels(sections, path)
        end

        private

        # Sections styled with the document title's own adornment.
        def reused_title(sections, title_adornment, path)
          return [] if title_adornment.empty?

          sections.select { |section| section.adornment.to_s == title_adornment }
                  .map do |section|
                    build_diagnostic(path: path, severity: SEVERITY,
                                     message: "#{section.title.inspect} reuses the document title's " \
                                              "#{title_adornment.inspect} adornment")
                  end
        end

        # Levels that carry more than one adornment.
        def mixed_levels(sections, path)
          sections.group_by(&:level).flat_map do |level, group|
            adornments = group.map(&:adornment).uniq
            next [] if adornments.length < 2

            group.map do |section|
              build_diagnostic(path: path, severity: SEVERITY,
                               message: "level #{level} mixes the " \
                                        "#{adornments.map(&:inspect).join(' and ')} adornments " \
                                        "(#{section.title.inspect})")
            end
          end
        end

        def sections(document)
          Ceradoc::Lint::Walker.nodes(document).grep(Ceradoc::Rst::Model::Section)
                               .reject { |section| section.adornment.to_s.empty? }
        end
      end
    end
  end
end
