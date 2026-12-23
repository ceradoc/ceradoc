# frozen_string_literal: true

module Ceradoc
  module Html
    module Drop
      class BibliographyDrop < Base
        def entries
          children_to_liquid(@model.entries)
        end
      end

      BibliographyDrop.for_model CoreModel::Bibliography
    end
  end
end
