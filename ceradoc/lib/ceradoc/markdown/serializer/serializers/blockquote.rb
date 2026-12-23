# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Blockquote < ElementSerializer
          handles_type ::Ceradoc::Markdown::Blockquote

          def call(element, _ctx)
            element.content.to_s.lines.each_with_index.map do |line, idx|
              bare = line.sub(/[\r\n]+\z/, '')
              trimmed = bare.sub(/\A\s+/, '')
              lazy = idx.positive? && trimmed == '-'
              lazy ? line : "> #{line}"
            end.join
          end
        end
      end
    end
  end
end
