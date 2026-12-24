# frozen_string_literal: true

module Ceradoc
  module Cham
    # Format-level CHAM validation (parsing-model validity), separate from
    # Metanorma document-class business requirements. Returns the typed
    # diagnostic currency with source line/column locations.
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
        diagnostics = Array(document.diagnostics).dup
        validate_frontmatter(document, diagnostics)
        validate_markers(document, diagnostics)
        validate_annotations(document, diagnostics)
        diagnostics
      end

      private

      def diagnostic(code, message, document, line: nil, column: nil, severity: 'error')
        Ceradoc::Lint::Diagnostic.new(
          code: code, anchor: document.frontmatter&.id || 'cham',
          line: line, column: column, severity: severity, message: message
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
        markers = Array(document.markers)
        ids = {}
        markers.each do |marker|
          if ids[marker.id]
            diagnostics << diagnostic('CHAM003', "duplicate CHAM marker ID #{marker.id}",
                                      document, line: marker.line, column: marker.column)
          end
          ids[marker.id] = marker

          next if marker.length.to_i <= 0

          block = Array(document.text_blocks)[marker.block_index]
          next unless block

          actual = block.text.to_s[marker.offset.to_i, marker.length.to_i]
          next if marker.text.nil? || actual == marker.text

          diagnostics << diagnostic(
            'CHAM003',
            "marker #{marker.id} text mismatch: expected #{marker.text.inspect}, got #{actual.inspect}",
            document, line: marker.line, column: marker.column
          )
        end
        validate_marker_sequence(document, markers, diagnostics)
        validate_marker_interleaving(document, markers, diagnostics)
      end

      def validate_marker_sequence(document, markers, diagnostics)
        ordered = markers.sort_by { |m| [m.block_index.to_i, m.offset.to_i, m.id.to_i] }
        ordered_ids = ordered.map(&:id)
        return if ordered_ids.empty? || ordered_ids == (1..ordered_ids.size).to_a

        first = ordered.each_with_index.find { |marker, index| marker.id != index + 1 }&.first
        diagnostics << diagnostic(
          'CHAM012', "marker IDs are not sequential from 1: #{ordered_ids.inspect}",
          document, line: first&.line, column: first&.column, severity: 'warning'
        )
      end

      def validate_marker_interleaving(document, markers, diagnostics)
        markers.group_by(&:block_index).each_value do |group|
          group.sort_by { |m| [m.offset.to_i, m.id.to_i] }.each_cons(2) do |left, right|
            left_end = left.offset.to_i + left.length.to_i
            right_end = right.offset.to_i + right.length.to_i
            next unless right.offset.to_i < left_end && left_end < right_end

            diagnostics << diagnostic(
              'CHAM011', "markers {#{left.id}} and {#{right.id}} interleave",
              document, line: right.line, column: right.column
            )
          end
        end
      end

      def validate_annotations(document, diagnostics)
        marker_ids = Array(document.markers).map(&:id)
        Array(document.sections).each do |section|
          meta = section.meta
          if meta&.nature && !NATURES.include?(meta.nature)
            diagnostics << diagnostic('CHAM004', "unknown annotation nature #{meta.nature.inspect}",
                                      document, line: section.line, column: section.column,
                                                severity: 'warning')
          end
          Array(section.entries).each do |entry|
            if entry.target&.type == 'marker' && !marker_ids.include?(entry.target.marker_id)
              diagnostics << diagnostic(
                'CHAM005',
                "annotation references missing marker {#{entry.target.marker_id}}",
                document, line: entry.line, column: entry.column
              )
            end
            if entry.kind.to_s.empty?
              diagnostics << diagnostic('CHAM006', 'annotation entry missing kind',
                                        document, line: entry.line, column: entry.column)
            end
          end
        end
      end
    end
  end
end
