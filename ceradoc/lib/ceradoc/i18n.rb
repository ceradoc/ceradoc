# frozen_string_literal: true

module Ceradoc
  # Internationalization support (i18n, #391-#393): inline language
  # selection (M1a), aligned mirror-tree declaration and validation
  # (M1b), and later transplant/QA stages.
  module I18n
    autoload :AlignedConfig, "#{__dir__}/i18n/aligned_config"
    autoload :Alignment, "#{__dir__}/i18n/alignment"
    autoload :AlignmentProvenance, "#{__dir__}/i18n/alignment_provenance"
    autoload :AlignmentUnit, "#{__dir__}/i18n/alignment_unit"
    autoload :AlignmentMap, "#{__dir__}/i18n/alignment_map"
    autoload :Transplant, "#{__dir__}/i18n/transplant"
    autoload :QaLint, "#{__dir__}/i18n/qa_lint"
  end
end
