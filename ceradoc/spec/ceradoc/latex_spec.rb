# frozen_string_literal: true

require 'spec_helper'
require 'json'

RSpec.describe Ceradoc::Latex do
  let(:fixture_dir) { File.expand_path('../fixtures/latex', __dir__) }
  let(:source) do
    <<~TEX
      \\documentclass{article}
      \\title{Test Document}
      \\author{Alice}
      \\begin{document}
      \\section{Introduction}
      Hello \\textbf{world} and \\emph{friends}. See \\ref{sec:next}.

      \\begin{itemize}
      \\item First item
      \\item Second item
      \\end{itemize}

      Math: $E = mc^2$.
      \\end{document}
    TEX
  end

  def deep_find(node, klass, seen = {}.compare_by_identity)
    deep_find_all(node, klass, seen).first
  end

  def deep_find_all(node, klass, seen = {}.compare_by_identity, out = [])
    return out unless node.is_a?(Ceradoc::CoreModel::Base)
    return out if seen[node]

    seen[node] = true
    out << node if node.is_a?(klass)
    node.class.attributes.each_key do |name|
      value = node.public_send(name)
      items = value.is_a?(Array) ? value : [value]
      items.each { |item| deep_find_all(item, klass, seen, out) }
    end
    out
  end

  def block_classes(document)
    document.blocks.map(&:class)
  end

  # The flat text an inline node carries: TextContent keeps it in `text`,
  # every other inline in `content`.
  def inline_text(node)
    node.is_a?(Ceradoc::CoreModel::TextContent) ? node.text : node.content
  end

  it 'parses through the sealed PARG artifact into the typed LaTeX model' do
    expect(File).to exist(described_class::Parser::ARTIFACT_PATH)
    model = described_class.parse(source)
    expect(model).to be_a(Ceradoc::Latex::Model::Document)
    expect(model.metadata.title).to eq('Test Document')
    expect(model.metadata.author).to eq('Alice')
    expect(block_classes(model)).to include(
      Ceradoc::Latex::Model::Section,
      Ceradoc::Latex::Model::Paragraph,
      Ceradoc::Latex::Model::UnorderedList
    )
    math_paragraph = model.blocks.reverse.find do |block|
      block.is_a?(Ceradoc::Latex::Model::Paragraph) &&
        block.inlines.any?(Ceradoc::Latex::Model::InlineMath)
    end
    expect(math_paragraph).not_to be_nil
  end

  it 'builds one typed class per LaTeX construct, with no shared attribute bag' do
    model = described_class.parse(source)
    paragraph = model.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Paragraph) }
    bold = paragraph.inlines.find { |inline| inline.is_a?(Ceradoc::Latex::Model::Bold) }

    # Each class declares only the attributes its own construct has.
    expect(Ceradoc::Latex::Model::Section.attributes.keys).not_to include(:src, :rows, :items)
    expect(Ceradoc::Latex::Model::Bold.attributes.keys).not_to include(:level, :content, :target)
    expect(bold.children).to all(be_a(Ceradoc::Latex::Model::Inline))
    expect(bold.children.first.content).to eq('world')
  end

  it 'registers every model class in a frozen TYPE_TO_CLASS wire table' do
    registry = Ceradoc::Latex::Model::TYPE_TO_CLASS
    expect(registry).to be_frozen
    expect(registry['Section']).to eq('Ceradoc::Latex::Model::Section')
    expect(registry['InlineMath']).to eq('Ceradoc::Latex::Model::InlineMath')
    expect(registry.values).to include('Ceradoc::Latex::Model::Table')
    expect(registry).not_to have_key('Base')
  end

  it 'serializes the typed model to JSON and rebuilds it through the framework' do
    model = described_class.parse_file(File.join(fixture_dir, 'article.tex'))
    rebuilt = Ceradoc::Latex::Model::Document.from_json(model.to_json)

    expect(rebuilt.blocks.map(&:class)).to eq(model.blocks.map(&:class))
    expect(rebuilt.metadata.title).to eq('Article Fixture')
    expect(rebuilt.to_json).to eq(model.to_json)
  end

  it 'lifts the LaTeX model to CoreModel through the generic hub' do
    core = Ceradoc.parse(source, format: :latex)
    expect(core).to be_a(Ceradoc::CoreModel::DocumentElement)
    expect(core.title).to eq('Test Document')
    expect(core.children.first).to be_a(Ceradoc::CoreModel::SectionElement)
    expect(core.children.first.title).to eq('Introduction')
  end

  it 'routes conversion through CoreModel rather than a LaTeX-specific target path' do
    output = Ceradoc.convert(source, from: :latex, to: :asciidoc)
    expect(output).to include('= Test Document')
    expect(output).to include('== Introduction')
    expect(output).to include('* First item')
    expect(output).to include('world')
  end

  it 'serializes back to LaTeX from the model' do
    output = described_class.serialize(described_class.parse(source))
    expect(output).to include('\\title{Test Document}')
    expect(output).to include('\\section{Introduction}')
    expect(output).to include('\\begin{itemize}')
  end

  it 'serializes a CoreModel tree by transforming it to the LaTeX model first' do
    core = Ceradoc.parse(source, format: :latex)
    output = described_class.serialize(core)
    expect(output).to include('\\documentclass{article}')
    expect(output).to include('\\section{Introduction}')
    expect(output).to include('\\begin{itemize}')
  end

  it 'serializes an HTML list whose item text is an inline run' do
    core = Ceradoc.parse('<ul><li>one</li><li>two</li></ul>', format: :html)

    output = described_class.serialize(core)

    expect(output).to include('\\begin{itemize}')
    expect(output).to include('\\item one')
    expect(output).to include('\\item two')
  end

  it 'refuses to serialize anything but the LaTeX model' do
    core = Ceradoc.parse(source, format: :latex)
    expect { described_class::Serializer.new.serialize(core) }
      .to raise_error(ArgumentError, /expected Ceradoc::Latex::Model::Document/)
  end

  it 'parses optional metadata arguments and display math delimiters' do
    tex = <<~TEX
      \\documentclass[12pt]{article}
      \\title[short]{Long Title}
      \\begin{document}
      \\section[Short]{Long Section}
      First line\\\\second line.

      \\[x^2 + y^2 = 1\\]
      Inline \\(a + b\\) math.
      \\end{document}
    TEX
    model = described_class.parse(tex)
    expect(model.metadata.document_class).to eq('article')
    expect(model.metadata.title).to eq('Long Title')
    expect(model.blocks.first).to be_a(Ceradoc::Latex::Model::Section)
    paragraph = model.blocks.find do |block|
      block.is_a?(Ceradoc::Latex::Model::Paragraph) &&
        block.inlines.any?(Ceradoc::Latex::Model::InlineMath)
    end
    expect(paragraph).not_to be_nil
    linebreak = model.blocks.find do |block|
      block.is_a?(Ceradoc::Latex::Model::Paragraph) &&
        block.inlines.any?(Ceradoc::Latex::Model::LineBreak)
    end
    expect(linebreak).not_to be_nil
    expect(model.blocks).to include(an_instance_of(Ceradoc::Latex::Model::MathBlock))

    serialized = described_class.serialize(model)
    expect(serialized).to include('\\\\')
  end

  it 'emits a figure environment once without duplicating its image' do
    tex = <<~TEX
      \\begin{document}
      \\begin{figure}
      \\includegraphics{plot.png}
      \\end{figure}
      \\end{document}
    TEX
    model = described_class.parse(tex)
    images = model.blocks.flat_map { |block| [block] + Array(block.blocks) }
                  .grep(Ceradoc::Latex::Model::Image)
    expect(images.length).to eq(1)
    core = described_class.to_core(model)
    expect(core.children.grep(Ceradoc::CoreModel::Image).length).to eq(1)
  end

  it 'parses article and report fixtures into the typed LaTeX model' do
    article = described_class.parse_file(File.join(fixture_dir, 'article.tex'))
    table = article.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Table) }
    expect(table.rows.map { |row| row.cells.map { |cell| cell.inlines.map(&:content) } })
      .to eq([[%w[Name], %w[Value]], [%w[Alpha], %w[1]], [%w[Beta], %w[2]]])
    figure = article.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Figure) }
    expect(figure.caption).to be_a(Ceradoc::Latex::Model::Caption)
    expect(figure.caption.inlines.map(&:content)).to eq(['Plot caption'])
    expect(figure.label).to eq('fig:plot')
    paragraph = article.blocks.find do |block|
      block.is_a?(Ceradoc::Latex::Model::Paragraph) &&
        block.inlines.any?(Ceradoc::Latex::Model::CrossReference)
    end
    expect(paragraph).not_to be_nil
    expect(paragraph.inlines.map(&:class))
      .to include(Ceradoc::Latex::Model::CrossReference,
                  Ceradoc::Latex::Model::Citation,
                  Ceradoc::Latex::Model::Link)

    report = described_class.parse_file(File.join(fixture_dir, 'report.tex'))
    expect(report.metadata.title).to eq('Report Fixture')
    expect(block_classes(report)).to include(
      Ceradoc::Latex::Model::Section,
      Ceradoc::Latex::Model::OrderedList,
      Ceradoc::Latex::Model::QuoteBlock,
      Ceradoc::Latex::Model::Verbatim,
      Ceradoc::Latex::Model::Paragraph
    )
  end

  it 'lifts article fixtures to CoreModel with typed tables, figures and references' do
    core = Ceradoc.parse_file(File.join(fixture_dir, 'article.tex'), format: :latex)
    expect(core).to be_a(Ceradoc::CoreModel::DocumentElement)
    expect(core.title).to eq('Article Fixture')

    table = deep_find(core, Ceradoc::CoreModel::Table)
    expect(table).not_to be_nil
    expect(table.rows.first.cells.map(&:content)).to eq(%w[Name Value])

    image = deep_find(core, Ceradoc::CoreModel::Image)
    expect(image.caption).to eq('Plot caption')
    expect(image.id).to eq('fig:plot')

    xref = deep_find(core, Ceradoc::CoreModel::CrossReferenceElement)
    expect(xref.target).to eq('sec:methods')
    expect(deep_find(core, Ceradoc::CoreModel::LinkElement)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::Footnote)).not_to be_nil

    asciidoc = Ceradoc.convert(File.read(File.join(fixture_dir, 'article.tex')),
                               from: :latex, to: :asciidoc)
    expect(asciidoc).to include('= Article Fixture')
    expect(asciidoc).to include('== Introduction')
    expect(asciidoc).to include('First item')
    expect(asciidoc).to include('Alpha')
  end

  it 'produces typed CoreModel nodes — no generic Block or InlineElement escape hatch' do
    core = Ceradoc.parse_file(File.join(fixture_dir, 'article.tex'), format: :latex)

    generic_blocks = []
    generic_inlines = []
    walk = lambda do |node|
      next unless node.is_a?(Ceradoc::CoreModel::Base)

      generic_blocks << node if node.instance_of?(Ceradoc::CoreModel::Block)
      generic_inlines << node if node.instance_of?(Ceradoc::CoreModel::InlineElement)
      node.class.attributes.each_key do |name|
        value = node.public_send(name)
        (value.is_a?(Array) ? value : [value]).each { |item| walk.call(item) }
      end
    end
    walk.call(core)
    expect(generic_blocks).to be_empty
    expect(generic_inlines).to be_empty
    expect(core.children).to all(be_a(Ceradoc::CoreModel::SectionElement))
  end

  it 'carries document metadata through typed CoreModel entries' do
    core = Ceradoc.parse_file(File.join(fixture_dir, 'article.tex'), format: :latex)
    entries = core.attributes.entries.to_h { |entry| [entry.key, entry.value] }

    expect(entries).to eq(
      'latex-author' => 'Alice',
      'latex-date' => '2026-01-01',
      'latex-documentclass' => 'article'
    )
    expect(core.attributes.entries).to all(be_a(Ceradoc::CoreModel::MetadataEntry))

    latex = Ceradoc::Latex::Transform::FromCoreModel.transform(core)
    expect(latex.metadata.author).to eq('Alice')
    expect(latex.metadata.date).to eq('2026-01-01')
    expect(latex.metadata.document_class).to eq('article')
    expect(latex.metadata.title).to eq('Article Fixture')
  end

  it 'attaches a section \label to its section so \ref targets resolve' do
    article = described_class.parse_file(File.join(fixture_dir, 'article.tex'))
    section = article.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Section) && block.label }
    expect(section.label).to eq('sec:methods')

    core = described_class.to_core(article)
    labelled = core.children.find { |child| child.is_a?(Ceradoc::CoreModel::SectionElement) && child.id }
    expect(labelled.id).to eq('sec:methods')
    expect(labelled.title).to eq('Methods')
  end

  it 'round-trips typed tables and figure captions through the model' do
    article = described_class.parse_file(File.join(fixture_dir, 'article.tex'))
    reparsed = described_class.parse(described_class.serialize(article))
    table = reparsed.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Table) }
    expect(table.rows.map { |row| row.cells.map { |cell| cell.inlines.map(&:content) } })
      .to eq([[%w[Name], %w[Value]], [%w[Alpha], %w[1]], [%w[Beta], %w[2]]])
    figure = reparsed.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Figure) }
    expect(figure.caption.inlines.map(&:content)).to eq(['Plot caption'])
    expect(figure.label).to eq('fig:plot')
  end

  it 'round-trips through CoreModel keeping sections, math, lists and tables' do
    core = Ceradoc.parse_file(File.join(fixture_dir, 'article.tex'), format: :latex)
    latex = Ceradoc.serialize(core, to: :latex)
    reparsed = described_class.parse(latex)

    expect(reparsed.metadata.title).to eq('Article Fixture')
    expect(block_classes(reparsed)).to include(
      Ceradoc::Latex::Model::Section,
      Ceradoc::Latex::Model::UnorderedList,
      Ceradoc::Latex::Model::Table,
      Ceradoc::Latex::Model::Figure,
      Ceradoc::Latex::Model::Verbatim,
      Ceradoc::Latex::Model::MathBlock
    )
    table = reparsed.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Table) }
    expect(table.rows.map { |row| row.cells.map { |cell| cell.inlines.map(&:content) } })
      .to eq([[%w[Name], %w[Value]], [%w[Alpha], %w[1]], [%w[Beta], %w[2]]])
    expect(latex).to include('$E = mc^2$')
    expect(latex).to include('\[x^2 + y^2 = 1\]')
    expect(latex).to include('\begin{itemize}')
  end

  it 'round-trips inline emphasis through CoreModel in both directions' do
    tex = <<~TEX
      \\begin{document}
      \\textbf{bold} \\emph{italic} \\texttt{code} \\underline{under} \\sout{gone}.
      \\end{document}
    TEX
    core = described_class.to_core(described_class.parse(tex))
    inlines = core.children.first.children
    expect(inlines.map(&:class)).to include(
      Ceradoc::CoreModel::BoldElement,
      Ceradoc::CoreModel::ItalicElement,
      Ceradoc::CoreModel::MonospaceElement,
      Ceradoc::CoreModel::UnderlineElement,
      Ceradoc::CoreModel::StrikethroughElement
    )

    latex = described_class::Transform::FromCoreModel.transform(core)
    rebuilt = latex.blocks.first.inlines.map(&:class)
    expect(rebuilt).to include(
      Ceradoc::Latex::Model::Bold,
      Ceradoc::Latex::Model::Italic,
      Ceradoc::Latex::Model::Monospace,
      Ceradoc::Latex::Model::Underline,
      Ceradoc::Latex::Model::Strikethrough
    )
  end

  it 'raises on an unmodelled LaTeX block instead of emitting a Ruby object dump' do
    document = Ceradoc::Latex::Model::Document.new(
      blocks: [Ceradoc::Latex::Model::Block.new]
    )
    expect { described_class.serialize(document) }.to raise_error(ArgumentError, /unmodelled LaTeX block/)
    expect { described_class.to_core(document) }.to raise_error(ArgumentError, /unmodelled LaTeX block/)
  end

  it 'preserves unsupported commands and environments as raw nodes' do
    tex = <<~'TEX'
      \begin{document}
      \unknowncmd{x} text.

      \begin{mystery}inner text\end{mystery}
      \end{document}
    TEX
    model = described_class.parse(tex)
    paragraph = model.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Paragraph) }
    expect(paragraph.inlines).to include(an_instance_of(Ceradoc::Latex::Model::RawInline))
    raw_env = model.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::RawEnvironment) }
    expect(raw_env.name).to eq('mystery')

    serialized = described_class.serialize(model)
    expect(serialized).to include('\unknowncmd{x}')
    expect(serialized).to include('\begin{mystery}')

    core = described_class.to_core(model)
    expect(deep_find(core, Ceradoc::CoreModel::RawInlineElement)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::PassBlock)).not_to be_nil
  end

  it 'expresses document structure in the grammar, not in a Ruby token walk' do
    # Every construct below is recognized by ceradoc-latex.parg; the parser
    # only walks the resulting capture tree.
    tex = <<~'TEX'
      \begin{document}
      \begin{description}
      \item[Term] Definition
      \end{description}

      \begin{center}
      Centered.
      \end{center}

      $$\int_0^1 x\,dx$$

      A \href{https://example.org}{\textbf{labelled}} link and \LaTeX{} logo.

      \begin{mystery}outer \begin{inner}nested\end{inner} tail\end{mystery}
      \end{document}
    TEX
    model = described_class.parse(tex)

    list = model.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::DescriptionList) }
    expect(list.items.first.label).to eq('Term')

    centered = model.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Environment) }
    expect(centered.name).to eq('center')

    expect(model.blocks).to include(an_instance_of(Ceradoc::Latex::Model::MathBlock))

    paragraph = model.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::Paragraph) }
    link = paragraph.inlines.grep(Ceradoc::Latex::Model::Link).first
    expect(link.target).to eq('https://example.org')
    expect(link.children).to include(an_instance_of(Ceradoc::Latex::Model::Bold))
    expect(paragraph.inlines.grep(Ceradoc::Latex::Model::Text).map(&:content)).to include('LaTeX')

    # A nested unknown environment keeps its body verbatim, delimiters and all.
    raw = model.blocks.find { |block| block.is_a?(Ceradoc::Latex::Model::RawEnvironment) }
    expect(raw.name).to eq('mystery')
    expect(raw.content).to eq('outer \begin{inner}nested\end{inner} tail')
  end

  it 'reads a source with no \begin{document} as a bare body' do
    model = described_class.parse("\\title{Bare}\n\\section{Intro}\nText.\n")
    expect(model.metadata.title).to eq('Bare')
    expect(model.blocks.first).to be_a(Ceradoc::Latex::Model::Section)
    expect(model.blocks.last).to be_a(Ceradoc::Latex::Model::Paragraph)
  end

  it 'round-trips a bare fragment without synthesizing a preamble' do
    text = "\\section{Intro}\nText.\n"
    canonical = described_class.serialize(described_class.parse(text))
    expect(canonical).not_to include('\\documentclass')

    reparsed = described_class.parse(canonical)
    expect(reparsed.metadata.document_class).to be_nil
    expect(described_class.serialize(reparsed)).to eq(canonical)
  end

  it 'reads a tabular grid, its column specification and its rules' do
    tex = <<~'TEX'
      \begin{document}
      \begin{tabular}{|l|r|}
      \hline
      Name & Value \\
      \hline
      Alpha & 1 \\
      \end{tabular}
      \end{document}
    TEX
    table = described_class.parse(tex).blocks.first
    expect(table.columns).to eq('|l|r|')
    expect(table.rows.map { |row| row.cells.map { |cell| cell.inlines.map(&:content) } })
      .to eq([[%w[Name], %w[Value]], [%w[Alpha], %w[1]]])
  end

  it 'carries a \multicolumn cell as a colspan with its column alignment' do
    tex = <<~'TEX'
      \begin{document}
      \begin{tabular}{|l|c|}
      \multicolumn{2}{|c|}{Head} \\
      a & 1 \\
      \end{tabular}
      \end{document}
    TEX
    core = described_class.to_core(described_class.parse(tex))
    table = deep_find(core, Ceradoc::CoreModel::Table)
    head = table.rows.first.cells.first
    expect(head.content).to eq('Head')
    expect(head.colspan).to eq(2)
    expect(head.alignment).to eq('center')

    canonical = described_class.serialize(core)
    expect(canonical).to include('\multicolumn{2}{c}{Head}')
    expect(described_class.serialize(described_class.parse(canonical))).to eq(canonical)
  end

  it 'keeps a \caption that sits outside any float as text instead of dropping it' do
    tex = "\\begin{document}\n\\caption{Stray}\n\\end{document}\n"
    block = described_class.parse(tex).blocks.first
    expect(block).to be_a(Ceradoc::Latex::Model::Paragraph)
    expect(block.inlines.map(&:content)).to eq(['Stray'])
  end

  it 'round-trips a \cite through CoreModel as a citation, not a cross-reference' do
    tex = "\\begin{document}\nCite \\cite{key} here.\n\\end{document}\n"
    core = described_class.to_core(described_class.parse(tex))

    citations = deep_find_all(core, Ceradoc::CoreModel::CitationElement)
    expect(citations.length).to eq(1)
    expect(citations.first.keys).to eq(['key'])
    expect(deep_find(core, Ceradoc::CoreModel::CrossReferenceElement)).to be_nil

    latex = Ceradoc.serialize(core, to: :latex)
    expect(latex).to include('\cite{key}')
    expect(latex).not_to include('\ref{key}')
  end

  it 'round-trips a multi-key \cite with its locator' do
    tex = "\\begin{document}\nSee \\cite[p.~3]{a,b}.\n\\end{document}\n"
    core = described_class.to_core(described_class.parse(tex))

    citation = deep_find(core, Ceradoc::CoreModel::CitationElement)
    expect(citation.keys).to eq(%w[a b])
    expect(citation.locator).to eq('p.~3')

    expect(Ceradoc.serialize(core, to: :latex)).to include('\cite[p.~3]{a,b}')
  end

  it 'round-trips \cite and \ref side by side without conflating them' do
    tex = "\\begin{document}\n\\cite{key} points at the bibliography, \\ref{sec:x} at a place.\n\\end{document}\n"
    core = described_class.to_core(described_class.parse(tex))

    expect(deep_find_all(core, Ceradoc::CoreModel::CitationElement).length).to eq(1)
    expect(deep_find_all(core, Ceradoc::CoreModel::CrossReferenceElement).length).to eq(1)

    latex = Ceradoc.serialize(core, to: :latex)
    expect(latex).to include('\cite{key}')
    expect(latex).to include('\ref{sec:x}')
  end

  it 'reads the optional argument of \cite as its locator' do
    model = described_class.parse("\\begin{document}\n\\cite[p.~3]{a} and \\cite{b}.\n\\end{document}\n")
    with_locator, without = model.blocks.first.inlines.grep(Ceradoc::Latex::Model::Citation)

    expect(with_locator.locator).to eq('p.~3')
    expect(without.locator).to be_nil
  end

  describe 'a list nested inside a list item' do
    let(:tex) do
      <<~'TEX'
        \begin{document}
        \begin{itemize}
        \item outer
        \begin{itemize}
        \item inner
        \end{itemize}
        \end{itemize}
        \end{document}
      TEX
    end

    it 'converts to nested ListBlock/ListItem nodes instead of raising' do
      core = described_class.to_core(described_class.parse(tex))

      outer = deep_find(core, Ceradoc::CoreModel::ListBlock)
      expect(outer.items.map(&:content)).to eq(['outer'])

      nested = outer.items.first.nested_list
      expect(nested).to be_a(Ceradoc::CoreModel::ListBlock)
      expect(nested.items.map(&:content)).to eq(['inner'])
    end

    it 'carries the flat text of an attached non-paragraph block' do
      core = described_class.to_core(described_class.parse(<<~'TEX'))
        \begin{document}
        \begin{itemize}
        \item
        \begin{quote}
        quoted
        \end{quote}
        \end{itemize}
        \end{document}
      TEX

      item = deep_find(core, Ceradoc::CoreModel::ListBlock).items.first
      expect(item.content).to eq('quoted')
      expect(deep_find(item, Ceradoc::CoreModel::QuoteBlock)).not_to be_nil
    end

    it 'round-trips the nesting back to LaTeX' do
      latex = Ceradoc.serialize(described_class.parse_to_core(tex), to: :latex)
      expect(latex.scan('\\begin{itemize}').length).to eq(2)
      expect(latex.scan('\\end{itemize}').length).to eq(2)
      expect(latex).to include('\item outer')
      expect(latex).to include('\item inner')
    end
  end

  describe 'inline runs' do
    it 'carries the flat text of every styled run in content' do
      core = described_class.to_core(described_class.parse(<<~'TEX'))
        \begin{document}
        \textbf{bold} \emph{emph} \textit{ital} \texttt{code} \underline{under} \sout{gone}
        \end{document}
      TEX

      inlines = core.children.first.children
      expect(inlines.map { |node| [node.class, inline_text(node)] }).to contain_exactly(
        [Ceradoc::CoreModel::BoldElement, 'bold'],
        [Ceradoc::CoreModel::ItalicElement, 'emph'],
        [Ceradoc::CoreModel::ItalicElement, 'ital'],
        [Ceradoc::CoreModel::MonospaceElement, 'code'],
        [Ceradoc::CoreModel::UnderlineElement, 'under'],
        [Ceradoc::CoreModel::StrikethroughElement, 'gone'],
        [Ceradoc::CoreModel::TextContent, ' '],
        [Ceradoc::CoreModel::TextContent, ' '],
        [Ceradoc::CoreModel::TextContent, ' '],
        [Ceradoc::CoreModel::TextContent, ' '],
        [Ceradoc::CoreModel::TextContent, ' ']
      )
    end

    it 'carries a hyperlink label in content, and the target for a bare \url' do
      core = described_class.to_core(described_class.parse(<<~'TEX'))
        \begin{document}
        \href{https://example.org}{label} and \url{https://example.net}.
        \end{document}
      TEX

      links = deep_find_all(core, Ceradoc::CoreModel::LinkElement)
      expect(links.map(&:content)).to eq(['label', 'https://example.net'])
      expect(links.map(&:target)).to eq(%w[https://example.org https://example.net])
    end

    it 'writes a bare \url back as \url, not as \href' do
      text = "\\begin{document}\nVisit \\url{https://example.net}.\n\\end{document}\n"
      canonical = described_class.serialize(described_class.parse(text))
      expect(canonical).to include('\url{https://example.net}')
      expect(canonical).not_to include('\href')
      expect(described_class.serialize(described_class.parse(canonical))).to eq(canonical)
    end

    it 'round-trips \textsc through CoreModel as a small-caps role span' do
      text = "\\begin{document}\nText \\textsc{small caps} here.\n\\end{document}\n"
      core = described_class.to_core(described_class.parse(text))
      span = deep_find(core, Ceradoc::CoreModel::SpanElement)
      expect(span.element_attributes.map { |a| [a.name, a.value] }).to eq([%w[role smallcaps]])

      canonical = described_class.serialize(core)
      expect(canonical).to include('\textsc{small caps}')
      expect(described_class.serialize(described_class.parse(canonical))).to eq(canonical)
    end

    it 'round-trips a description environment as a DefinitionList' do
      text = <<~'TEX'
        \begin{document}
        \begin{description}
        \item[Alpha] The first Greek letter
        \item[Beta] The second Greek letter
        \end{description}
        \end{document}
      TEX
      core = described_class.to_core(described_class.parse(text))
      list = deep_find(core, Ceradoc::CoreModel::DefinitionList)
      expect(list.items.map { |item| [item.term, item.definitions] })
        .to eq([['Alpha', ['The first Greek letter']], ['Beta', ['The second Greek letter']]])

      canonical = described_class.serialize(core)
      expect(canonical).to include('\begin{description}')
      expect(canonical).to include('\item[Alpha] The first Greek letter')
      expect(described_class.serialize(described_class.parse(canonical))).to eq(canonical)
    end

    it 'keeps the styled run text when it is written to Markdown' do
      expect(Ceradoc.convert('\\textbf{x}', from: :latex, to: :markdown)).to eq('**x**')
      expect(Ceradoc.convert('\\emph{x}', from: :latex, to: :markdown)).to eq('*x*')
      expect(Ceradoc.convert('\\textit{x}', from: :latex, to: :markdown)).to eq('*x*')
      expect(Ceradoc.convert('\\texttt{x}', from: :latex, to: :markdown)).to eq('`x`')
      expect(Ceradoc.convert('\\sout{x}', from: :latex, to: :markdown)).to eq('~~x~~')
      expect(Ceradoc.convert('\\href{https://example.org}{label}', from: :latex, to: :markdown))
        .to eq('[label](https://example.org)')
    end

    it 'keeps the styled run text when it is written to HTML' do
      html = Ceradoc.convert('A \\textbf{bold} run.', from: :latex, to: :html)
      expect(html).to include('<strong>bold</strong>')
    end

    it 'reads a lane that carries only flat text back into a styled run' do
      latex = Ceradoc.convert('*x*', from: :asciidoc, to: :latex)
      expect(latex).to include('\textbf{x}')
    end
  end

  it 'keeps the sealed PARG artifact in sync with the grammar source' do
    skip 'native extension unavailable' unless Ceradoc::Native.available?

    compiled = JSON.parse(
      Ceradoc::Native.compile_artifact(File.read(described_class::Parser::SOURCE_PATH), nil)
    )
    committed = JSON.parse(File.read(described_class::Parser::ARTIFACT_PATH))
    expect(compiled['semantics_hash']).to eq(committed['semantics_hash'])
    expect(compiled['source_hash']).to eq(committed['source_hash'])
  end

  describe 'a passthrough block' do
    let(:raw) { "\\begin{mystery}\n\\alpha + \\beta\n\\end{mystery}" }
    let(:core) do
      Ceradoc::CoreModel::DocumentElement.new(
        title: 'Passthrough',
        children: [Ceradoc::CoreModel::PassBlock.new(content: raw)]
      )
    end

    it 'dispatches PassBlock through its own correspondence hook' do
      expect(Ceradoc::Latex::Transform::Correspondence.from_core(Ceradoc::CoreModel::PassBlock))
        .to eq(:convert_pass_block)
      expect(Ceradoc::Latex::Transform::Correspondence.from_core(Ceradoc::CoreModel::Block))
        .to eq(:convert_block)
    end

    it 'lifts a PassBlock to a RawBlock instead of a paragraph' do
      model = Ceradoc::Latex::Transform::FromCoreModel.transform(core)

      expect(model.blocks.length).to eq(1)
      expect(model.blocks.first).to be_a(Ceradoc::Latex::Model::RawBlock)
      expect(model.blocks.first.content).to eq(raw)
    end

    it 'lifts RawBlock and RawEnvironment back to the identical PassBlock content' do
      raw_block = Ceradoc::Latex::Model::RawBlock.new(content: raw)
      from_raw = Ceradoc::Latex::Transform::ToCoreModel.transform(
        Ceradoc::Latex::Model::Document.new(blocks: [raw_block])
      )
      expect(from_raw.children.first).to be_a(Ceradoc::CoreModel::PassBlock)
      expect(from_raw.children.first.content).to eq(raw)

      environment = Ceradoc::Latex::Model::RawEnvironment.new(name: 'mystery',
                                                              content: "\n\\alpha + \\beta\n")
      from_environment = Ceradoc::Latex::Transform::ToCoreModel.transform(
        Ceradoc::Latex::Model::Document.new(blocks: [environment])
      )
      expect(from_environment.children.first).to be_a(Ceradoc::CoreModel::PassBlock)
      expect(from_environment.children.first.content).to eq(raw)
    end

    it 'round-trips a passthrough block byte-for-byte through LaTeX source' do
      latex = described_class.serialize(core)
      expect(latex).to include(raw)

      reparsed = described_class.parse(latex)
      expect(reparsed.blocks.grep(Ceradoc::Latex::Model::RawEnvironment).length).to eq(1)

      back = described_class.to_core(reparsed)
      pass = back.children.find { |node| node.is_a?(Ceradoc::CoreModel::PassBlock) }
      expect(pass).not_to be_nil
      expect(pass.content).to eq(raw)
    end
  end

  describe Ceradoc::Latex::Transform::Correspondence do
    it 'loads LaTeX correspondence hooks for both dispatch directions' do
      expect(described_class.to_core(Ceradoc::Latex::Model::Paragraph)).to eq(:convert_paragraph)
      expect(described_class.to_core(Ceradoc::Latex::Model::Citation)).to eq(:convert_citation)
      expect(described_class.from_core(Ceradoc::CoreModel::ParagraphBlock)).to eq(:convert_paragraph)
      expect(described_class.from_core(Ceradoc::CoreModel::CitationElement)).to eq(:convert_citation)
    end

    it 'walks class ancestors so an unlisted subclass inherits its parent hook' do
      expect(described_class.from_core(Ceradoc::CoreModel::LiteralBlock)).to eq(:convert_block)
    end

    it 'keeps the loaded table frozen' do
      expect(described_class.table).to be_frozen
    end
  end
end
