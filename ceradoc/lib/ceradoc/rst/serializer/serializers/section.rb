# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Section and Title: a title line underlined with the level's
        # adornment character, repeated to at least the title's width.
        class Section < Base
          # An underline must be at least as long as its title; the source
          # spelling is reproduced exactly.
          MIN_WIDTH = 1

          def serialize(node)
            adornment = node.adornment || Model.adornment_for(node.level)
            width = [node.title.to_s.length, MIN_WIDTH].max
            lines = []
            lines << (adornment * width) if node.is_a?(Model::Section) && node.overline
            lines << node.title.to_s
            lines << (adornment * width)
            body = emit_blocks(node.blocks)
            lines.push('', body) unless body.empty?
            lines.join("\n")
          end
        end

        # The promoted document title: same spelling, always underlined.
        class Title < Section
          def serialize(node)
            adornment = node.adornment || Model::ADORNMENTS.first
            width = [node.text.to_s.length, MIN_WIDTH].max
            "#{node.text}\n#{adornment * width}"
          end
        end
      end
    end
  end
end
