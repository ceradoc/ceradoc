# frozen_string_literal: true

RSpec.describe 'Ceradoc warning routing' do
  let(:fallback_notice) do
    '[Lutaml::Model] native KV fallback for Ceradoc::CoreModel::TextContent ' \
      "(hash); falling back to the Ruby lane: hydrated node must be a Hash\n"
  end
  let(:ceradoc_notice) { "[Ceradoc] Warning: Include file not found: no.adoc\n" }

  around do |example|
    Ceradoc::Configurable.reset_configuration!
    example.run
    Ceradoc::Configurable.reset_configuration!
  end

  describe 'Ceradoc::Warnings.install!' do
    it 'owns Warning.warn for the process' do
      expect(Ceradoc::Warnings).to be_installed
    end

    it 'is idempotent' do
      expect { 2.times { Ceradoc::Warnings.install! } }
        .not_to(change { Warning.singleton_class.ancestors.count })
    end
  end

  describe 'a stamped dependency notice' do
    it 'is demoted below the default logging level' do
      expect { Warning.warn(fallback_notice) }.not_to output.to_stderr
    end

    it 'reaches the configured logging output at :debug' do
      io = StringIO.new
      Ceradoc.configure { |config| config.logging.level = :debug }
      Ceradoc.configure { |config| config.logging.output = io }

      Warning.warn(fallback_notice)

      expect(io.string).to include('native KV fallback')
    end

    it 'is demoted again when the level is raised' do
      io = StringIO.new
      Ceradoc.configure { |config| config.logging.output = io }
      Ceradoc.configure { |config| config.logging.level = :warn }

      Warning.warn(fallback_notice)

      expect(io.string).to be_empty
    end
  end

  describe "Ceradoc's own notices" do
    it 'still reach stderr at the default level' do
      expect { Warning.warn(ceradoc_notice) }
        .to output(ceradoc_notice).to_stderr
    end

    it 'still reach stderr when the level is :debug and output is redirected' do
      io = StringIO.new
      Ceradoc.configure { |config| config.logging.level = :debug }
      Ceradoc.configure { |config| config.logging.output = io }

      expect { Warning.warn(ceradoc_notice) }.to output(ceradoc_notice).to_stderr
    end
  end

  describe 'an unstamped warning' do
    it 'still reaches stderr' do
      expect { Kernel.warn("plain ruby notice\n") }
        .to output("plain ruby notice\n").to_stderr
    end
  end

  describe 'Kernel.warn' do
    it 'routes a stamped notice through the policy too' do
      expect { Kernel.warn(fallback_notice) }.not_to output.to_stderr
    end
  end
end
