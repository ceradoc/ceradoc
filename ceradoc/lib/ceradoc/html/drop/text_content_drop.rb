# frozen_string_literal: true

module Ceradoc
  module Html
    module Drop
      class TextContentDrop < Base
        def text
          Escape.escape_html(@model.text.to_s)
        end
      end

      TextContentDrop.for_model CoreModel::TextContent
    end
  end
end
