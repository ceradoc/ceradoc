# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `\includegraphics[options]{path}`. A bare image carries no caption in
      # LaTeX; the caption/label pair is only meaningful inside a `figure`
      # float, and is attached here when one was lifted out of it.
      class Image < Block
        attribute :src, :string
        attribute :alt, :string
        attribute :caption, Caption
        attribute :label, :string
      end
    end
  end
end
