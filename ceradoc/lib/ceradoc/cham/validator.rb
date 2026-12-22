# frozen_string_literal: true

module Ceradoc
  module Cham
    # Format-level CHAM validation (parsing-model validity), separate from
    # Metanorma document-class business requirements.
    class Validator
      ROLES = %w[author editor annotator translator commentator].freeze
      NATURES = %w[
        zhuan gu zhu zhangju jian jijie jizhu shu zhengyi yinyi kaozheng pingdian
        commentary translation annotation exegesis notes
      ].freeze

      def self.validate(document)
        new.validate(document)
      end

      def validate(document)
        diagnostics = []
        validate_frontmatter(document, diagnostics)
        validate_markers(document, diagnostics)
        validate_annotations(document, diagnostics)
        diagnostics
      end

      private

      def diagnostic(code, message, document, severity: 'error')
        Ceradoc::Lint::Diagnostic.new(
          code: code, anchor: document.frontmatter&.id || 'cham',
          line: nil, severity: severity, message: message
        )
      end

      def validate_frontmatter(document, diagnostics)
        meta = document.frontmatter
        unless meta&.type
          diagnostics << diagnostic('CHAM001', 'missing CHAM frontmatter', document)
          return
        end

        return unless meta.type == 'primary'

        diagnostics << diagnostic('CHAM001', 'primary CHAM frontmatter missing title', document) if meta.title.to_s.empty?
        diagnostics << diagnostic('CHAM001', 'primary CHAM frontmatter missing id', document) if meta.id.to_s.empty?
        diagnostics << diagnostic('CHAM002', "unknown CHAM genre #{meta.genre.inspect}", document, severity: 'warning') if meta.genre && !%w[poetry prose mixed drama].include?(meta.genre)
        Array(meta.contributors).each do |contributor|
          diagnostics << diagnostic('CHAM002', "unknown contributor role #{contributor.role.inspect}", document, severity: 'warning') if contributor.role && !ROLES.include?(contributor.role)
        end
      end

      def validate_markers(document, diagnostics)
        ids = {}
        Array(document.markers).each do |marker|
          diagnostics << diagnostic('CHAM003', "duplicate CHAM marker ID #{marker.id}", document) if ids[marker.id]
          ids[marker.id] = marker

          next if marker.length.to_i <= 0

          block = Array(document.text_blocks)[marker.block_index]
          next unless block

          actual = block.text.to_s[marker.offset.to_i, marker.length.to_i]
          next if marker.text.nil? || actual == marker.text

          diagnostics << diagnostic('CHAM003',
                                    "marker #{marker.id} text mismatch: expected #{marker.text.inspect}, got #{actual.inspect}",
                                    document)
        end
      end

      def validate_annotations(document, diagnostics)
        marker_ids = Array(document.markers).map(&:id)
        Array(document.sections).each do |section|
          meta = section.meta
          diagnostics << diagnostic('CHAM004', "unknown annotation nature #{meta.nature.inspect}", document, severity: 'warning') if meta&.nature && !NATURES.include?(meta.nature)
          Array(section.entries).each do |entry|
            if entry.target&.type == 'marker' && !marker_ids.include?(entry.target.marker_id)
              diagnostics << diagnostic('CHAM005',
                                        "annotation references missing marker {#{entry.target.marker_id}}",
                                        document)
            end
            diagnostics << diagnostic('CHAM006', 'annotation entry missing kind', document) if entry.kind.to_s.empty?
          end
        end
      end
    end
  end
end
