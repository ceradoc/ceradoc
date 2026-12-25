# frozen_string_literal: true

require 'yaml'

module Ceradoc
  module Roundtrip
    class Vector
      # The expected-downgrade ledger: corpus cases whose CURRENT output is
      # sealed on purpose, because a documented format limitation or a filed
      # defect makes it lossy today.
      #
      # Unlike +loader_gaps.yml+ and +producer_gaps.yml+ this file is
      # HAND-MAINTAINED: a person reads the format's correspondence table or
      # limitations list, decides that the loss is expected, and writes the
      # reason here. The sealer then records that reason next to every vector
      # it seals for the case (+manifest.yml+), and keeps sealing the case
      # even when the round-trip harness reports it — so a later fix shows up
      # as a deliberate vector change (a re-seal) instead of a surprise.
      #
      # Two rules keep the ledger honest, both enforced by the vector spec:
      #
      # - every id is a corpus case id, and every one of them has a sealed
      #   vector;
      # - a ledger case that the round-trip harness still fails MUST also be
      #   in +known_failures.yml+ (the harness pends it there). A ledger case
      #   that is not a known failure is an annotation on a case that already
      #   round-trips: the loss is in what the format can express, not in the
      #   harness's properties.
      #
      # Never add an entry to make CI green: an entry says "this output is
      # expected and someone wrote down why".
      class ExpectedDowngrades
        # @param entries [Hash{String=>String}] case id => reason
        def initialize(entries) = @entries = entries

        def self.load(file = Store::EXPECTED_DOWNGRADES)
          new(YAML.safe_load_file(file) || {})
        end

        def include?(case_id) = @entries.key?(case_id)

        def reason(case_id) = @entries[case_id]

        def ids = @entries.keys

        # @param cases [Array<Case>] a corpus
        # @return [Array<Case>] the cases this ledger names, in corpus order
        def select(cases) = cases.select { |kase| include?(kase.id) }
      end
    end
  end
end
