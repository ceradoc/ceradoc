# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # Strong emphasis: `**text**`.
      class Strong < Base
        attribute :children, Base, collection: true, default: []

        key_value do
          map 'children', to: :children, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
