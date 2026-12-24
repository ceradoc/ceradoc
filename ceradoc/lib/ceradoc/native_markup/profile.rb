# frozen_string_literal: true

module Ceradoc
  module NativeMarkup
    # Base configuration object for a native-language markup profile.
    class Profile
      attr_reader :name

      def initialize(name = nil)
        @name = name || self.class.name.to_s.split('::').last.downcase
      end

      def native_space = nil

      def delimiter_chars = {}.freeze

      def delimiter_alphabet = [].freeze

      def bracket_aliases = {}.freeze

      def paired_markers = {}.freeze

      def attribute_replacements = {}.freeze

      def list_marker_map = {}.freeze

      def fence_chars = {}.freeze

      def caption_markers = [].freeze

      def digit_map = {}.freeze

      def list_marker(char)
        list_marker_map[char]
      end

      def ascii_digits(text)
        text.each_char.map { |char| digit_map.fetch(char, char) }.join
      end

      def attribute_replacement(char)
        attribute_replacements.fetch(char, char)
      end
    end
  end
end
