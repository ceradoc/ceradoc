# frozen_string_literal: true

module Ceradoc
  module CoreModel
    module BaseAttributes; end

    # Attributes on Base that reference Base's own subclasses.
    #
    # Declared here, in a reopen, instead of inside base.rb: the direct
    # constants cannot resolve there (ElementAttribute/MetadataEntry
    # inherit Base, so their autoload fires while Base is still loading
    # — a circular autoload that raises on Ruby 3.3), and lutaml-model
    # 0.8.193 string references crash in ensure_namespace_eager_loaded
    # (frozen accumulator). By the time this file loads, Base is complete
    # and the subclass constants resolve cleanly through their autoloads.
    class Base
      # @!attribute element_attributes
      #   @return [Array<ElementAttribute>] collection of element attributes
      attribute :element_attributes, ElementAttribute, collection: true

      # @!attribute metadata_entries
      #   @return [Array<MetadataEntry>] additional metadata entries
      attribute :metadata_entries, MetadataEntry, collection: true
    end
  end
end
