# frozen_string_literal: true

module Ceradoc
  module Html
    module Drop
      class DefinitionListDrop < Base
        def items
          children_to_liquid(@model.items)
        end
      end

      DefinitionListDrop.for_model CoreModel::DefinitionList
    end
  end
end
