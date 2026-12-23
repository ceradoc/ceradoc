# frozen_string_literal: true

module Ceradoc
  module Html
    module Drop
      class TocDrop < Base
        def entries
          children_to_liquid(@model.entries)
        end
      end

      TocDrop.for_model CoreModel::Toc
    end
  end
end
