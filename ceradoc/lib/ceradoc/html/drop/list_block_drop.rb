# frozen_string_literal: true

module Ceradoc
  module Html
    module Drop
      class ListBlockDrop < Base
        def html_tag
          TagMapping.tag_for(@model.marker_type)
        end

        def items
          children_to_liquid(@model.items)
        end
      end

      ListBlockDrop.for_model CoreModel::ListBlock
    end
  end
end
