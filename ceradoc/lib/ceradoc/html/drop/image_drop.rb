# frozen_string_literal: true

module Ceradoc
  module Html
    module Drop
      class ImageDrop < Base
        def inline?
          @model.inline == true
        end

        def src
          @model.src
        end

        def alt
          @model.alt
        end

        def width
          @model.width
        end

        def height
          @model.height
        end

        def caption
          optional_text(@model.caption)
        end
      end

      ImageDrop.for_model CoreModel::Image
    end
  end
end
