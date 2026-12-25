# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `[[AnnexA]]` — a reusable address for the block that follows it.
      class Anchor < Base
        attribute :anchor_id, :string

        def id
          anchor_id
        end
      end
    end
  end
end
