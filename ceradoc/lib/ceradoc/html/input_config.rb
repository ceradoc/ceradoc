# frozen_string_literal: true

require 'tmpdir'

module Ceradoc
  module Html
    # Per-Ractor HTML input configuration. Option readers are defined from
    # shareable blocks so the same configuration object is callable from
    # non-main Ractors; the values and the inline override stack stay on the
    # instance (owned by the current Ractor through RactorSupport).
    class InputConfig
      def initialize
        @values = {
          unknown_tags: :pass_through,
          input_format: :html,
          html_version: :html4,
          external_images: false,
          destination: nil,
          sourcedir: nil,
          image_counter: 1,
          image_counter_pattern: '%03d',
          em_delimiter: '_',
          strong_delimiter: '*',
          tag_border: ' ',
          split_sections: nil,
          renumber_anchors: false,
          doc_width: 1000,
          plugins: [],
          track_time: false
        }
        @inline_options = {}
      end

      def with(options = {})
        old_options = @inline_options
        @inline_options = options
        result = yield
        @inline_options = old_options
        result
      end

      def self.declare_option(option)
        RactorSupport.define_shareable_method(self, option) do
          @inline_options[option] || @values[option]
        end
        RactorSupport.define_shareable_method(self, :"#{option}=") do |value|
          @values[option] = value
        end
      end

      declare_option :unknown_tags
      declare_option :tag_border
      declare_option :external_images
      declare_option :destination
      declare_option :sourcedir
      declare_option :image_counter
      declare_option :image_counter_pattern
      declare_option :input_format
      declare_option :html_version
      declare_option :split_sections
      declare_option :renumber_anchors
      declare_option :doc_width
      declare_option :plugins
      declare_option :track_time
    end
  end
end
