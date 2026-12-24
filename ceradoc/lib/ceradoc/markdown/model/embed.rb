# frozen_string_literal: true

module Ceradoc
  module Markdown
    # Markdown host representation of an `embed::target[options]`
    # directive — the document-grain sibling of Include.
    class Embed < Base
      attribute :target, :string
      attribute :raw_options, :string, default: -> { '' }
    end
  end
end
