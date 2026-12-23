# frozen_string_literal: true

module Ceradoc
  module Html
    module Drop
      class FootnoteDrop < Base
        def footnote_id
          @model.id || ''
        end

        def content
          Escape.escape_html(extract_text(@model.content || @model.inline_content))
        end

        def inline?
          footnote_id.empty?
        end
      end

      FootnoteDrop.for_model CoreModel::FootnoteReference
      FootnoteDrop.for_model CoreModel::Footnote
    end
  end
end
