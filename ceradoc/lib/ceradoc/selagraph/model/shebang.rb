# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `#!/usr/bin/env selagraph` — the interpreter line. Only ever the
      # first line of a document.
      class Shebang < Base
        attribute :text, :string
      end
    end
  end
end
