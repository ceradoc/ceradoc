# frozen_string_literal: true

module Ceradoc
  module Rst
    module Lint
      # The docutils directive vocabulary the RST rules check against: how
      # each directive's argument is used, and which options it accepts.
      #
      # Declared ONCE, as data, so {DirectiveArguments} and
      # {DirectiveOptions} read the same table instead of each carrying a
      # copy of docutils. A directive the table does not name is not checked
      # at all — a role or a sphinx extension may legitimately add one, and a
      # lint must not guess.
      module DirectiveTable
        # `:required`  exactly one argument (`.. figure:: a.png`)
        # `:optional`  zero or one (`.. note:: a title`)
        # `:none`      no argument (`.. transition::`)
        ARGUMENTS = {
          'attention' => :optional,
          'caution' => :optional,
          'class' => :optional,
          'code' => :optional,
          'code-block' => :optional,
          'container' => :optional,
          'contents' => :optional,
          'csv-table' => :optional,
          'danger' => :optional,
          'error' => :optional,
          'figure' => :required,
          'hint' => :optional,
          'image' => :required,
          'important' => :optional,
          'include' => :required,
          'list-table' => :optional,
          'note' => :optional,
          'parsed-literal' => :none,
          'raw' => :required,
          'replace' => :required,
          'rubric' => :required,
          'sidebar' => :optional,
          'sourcecode' => :optional,
          'table' => :optional,
          'tip' => :optional,
          'topic' => :optional,
          'transition' => :none,
          'warning' => :optional
        }.freeze

        # Options every directive accepts, then the ones particular to it.
        COMMON_OPTIONS = %w[class name].freeze
        IMAGE_OPTIONS = %w[align alt height scale target width].freeze
        CODE_OPTIONS = %w[caption dedent emphasize-lines linenos number-lines].freeze
        TABLE_OPTIONS = %w[align caption header-rows stub-columns width widths].freeze

        OPTIONS = {
          'code' => CODE_OPTIONS,
          'code-block' => CODE_OPTIONS,
          'container' => %w[],
          'contents' => %w[backlinks depth local],
          'csv-table' => %w[align caption delimiter encoding file header-rows header-rows-delimiter keep-space-newlines quote-prefixes quoting stub-columns widths],
          'figure' => %w[figclass figwidth] + IMAGE_OPTIONS,
          'image' => IMAGE_OPTIONS,
          'include' => %w[encoding end-before start-after tab-width],
          'list-table' => TABLE_OPTIONS,
          'parsed-literal' => CODE_OPTIONS,
          'raw' => %w[encoding file url],
          'sidebar' => %w[],
          'sourcecode' => CODE_OPTIONS,
          'table' => TABLE_OPTIONS,
          'topic' => %w[]
        }.freeze

        module_function

        # How +name+ uses its argument, nil when the table does not name it.
        def argument_usage(name)
          ARGUMENTS[name.to_s]
        end

        # Every option +name+ accepts, nil when the table does not name it.
        # An entry absent from OPTIONS is an admonition-like directive that
        # accepts the common options only.
        def options(name)
          key = name.to_s
          return nil unless ARGUMENTS.key?(key)

          (COMMON_OPTIONS + OPTIONS.fetch(key, %w[])).uniq.freeze
        end
      end
    end
  end
end
