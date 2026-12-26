# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'ceradoc/selagraph'

RSpec.describe 'Selagraph lint rules' do
  def lint(text, name = 'doc.sel')
    Dir.mktmpdir do |dir|
      path = File.join(dir, name)
      File.write(path, text)
      Ceradoc::Lint.run(path, format: :selagraph)
    end
  end

  let(:vocabulary) do
    <<~SEL
      ~~ Doc
      use iso-standard

      module iso-standard {
        type scope extends section { requires: title, allows: [paragraph, list] }
        type bare extends section { allows: [] }
        meta identifier { docnumber: string }
      }
    SEL
  end

  it 'declares its rule set to the Context lint registry' do
    expect(Ceradoc::Lint.registry.rule_ids(:selagraph))
      .to contain_exactly('SEL001', 'SEL002', 'SEL003')
  end

  it 'reports nothing for a document whose types resolve' do
    text = "#{vocabulary}\n~~ A section\ntype: iso-standard.scope\n\nhello\n"

    expect(lint(text)).to be_empty
  end

  describe Ceradoc::Selagraph::Lint::BlockTypes do
    it 'reports a type no module of the document declares' do
      text = "#{vocabulary}\n[type: no-such.thing]\n--\nx\n--\n"

      expect(lint(text).map(&:code)).to eq(%w[SEL001])
      expect(lint(text).first.message).to include('no-such.thing')
    end

    it 'reports a declared module used with an undeclared type' do
      text = "#{vocabulary}\n[type: iso-standard.nope]\n--\nx\n--\n"

      expect(lint(text).map(&:code)).to eq(%w[SEL001])
    end

    it 'leaves a module the document only uses alone' do
      text = "~~ Doc\nuse other-mod\n\n[type: other-mod.thing]\n--\ny\n--\n"

      expect(lint(text)).to be_empty
    end

    it 'is an error: nothing downstream can resolve the block' do
      expect(lint("#{vocabulary}\n[type: no-such.thing]\n--\nx\n--\n").map(&:severity))
        .to eq(%w[error])
    end
  end

  describe Ceradoc::Selagraph::Lint::SlotCardinality do
    it 'reports a slot the type requires and the block does not fill' do
      text = "#{vocabulary}\n--\nhello\n--\n\n[type: iso-standard.scope]\n--\nbody only\n--\n"

      diagnostics = lint(text)
      expect(diagnostics.map(&:code)).to eq(%w[SEL002])
      expect(diagnostics.first.message).to include('requires the title slot')
    end

    it 'accepts a typed section, whose title fills the required slot' do
      text = "#{vocabulary}\n~~ A section\ntype: iso-standard.scope\n\nhello\n"

      expect(lint(text).select { |d| d.code == 'SEL002' }).to be_empty
    end

    it 'reports a filled slot the type does not allow' do
      text = "#{vocabulary}\n~~ A titled section\ntype: iso-standard.bare\n\nhello\n"

      diagnostics = lint(text)
      expect(diagnostics.map(&:code)).to eq(%w[SEL002])
      expect(diagnostics.first.message).to include('title slot is not allowed')
    end

    it 'is an error: the author data is silently dropped or missing' do
      text = "#{vocabulary}\n--\nhello\n--\n\n[type: iso-standard.scope]\n--\nbody only\n--\n"

      expect(lint(text).map(&:severity)).to eq(%w[error])
    end
  end

  describe Ceradoc::Selagraph::Lint::Interpolations do
    it 'resolves a meta group field the document declares' do
      text = "#{vocabulary}\nValue { iso-standard.meta.identifier.docnumber } here.\n"

      expect(lint(text)).to be_empty
    end

    it 'reports a meta group the module does not declare' do
      text = "#{vocabulary}\n{ iso-standard.meta.nope.field }\n"

      expect(lint(text).map(&:code)).to eq(%w[SEL003])
      expect(lint(text).first.message).to include('no meta group iso-standard.nope')
    end

    it 'reports a field the meta group does not declare' do
      text = "#{vocabulary}\n{ iso-standard.meta.identifier.nope }\n"

      expect(lint(text).map(&:code)).to eq(%w[SEL003])
    end

    it 'reports a path naming no module of the document' do
      text = "#{vocabulary}\n{ no-mod.meta.a.b }\n"

      expect(lint(text).map(&:code)).to eq(%w[SEL003])
    end

    it 'leaves a bare name alone: it is a context binding, not a path' do
      text = "#{vocabulary}\n~~ Doc\nmode: interpretive\n\nValue { blank } here.\n"

      expect(lint(text)).to be_empty
    end

    it 'reads a this-qualified path against the same vocabulary' do
      text = "#{vocabulary}\n{ this.iso-standard.meta.identifier.docnumber }\n"

      expect(lint(text)).to be_empty
    end

    it 'is an error: an unresolved interpolation evaluates to nothing' do
      expect(lint("#{vocabulary}\n{ no-mod.meta.a.b }\n").map(&:severity)).to eq(%w[error])
    end
  end
end
