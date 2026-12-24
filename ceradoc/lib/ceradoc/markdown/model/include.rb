# frozen_string_literal: true

module Ceradoc
  module Markdown
    # Markdown host representation of an `include::target[options]`
    # directive. Parsing turns directives into CoreModel::Include link
    # nodes; this format-model node is the serialization counterpart so a
    # per-file round-trip preserves the directive text.
    class Include < Base
      attribute :target, :string
      attribute :raw_options, :string, default: -> { '' }
    end
  end
end
