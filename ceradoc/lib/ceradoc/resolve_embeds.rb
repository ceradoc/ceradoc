# frozen_string_literal: true

module Ceradoc
  # Explicit adoption pass for {CoreModel::Embed} link nodes (#397).
  #
  # Parse leaves every +embed::+ directive as a link node; this pass —
  # never parse — splices the adopted document in:
  #
  # * the embedded document's body children replace the directive;
  # * its header is NOT spliced — the policy's selected metadata keys
  #   merge into the including document's attributes only where absent
  #   (the including document's header wins);
  # * top-level headings of the embedded document that match a heading
  #   of the including document are skipped with all subclauses
  #   (clause dedup, policy-controlled);
  # * adopted children may carry their own +embed::+ directives — the
  #   pass recurses up to +max_depth+;
  # * the policy caps embeds per document (default 1, standoc parity)
  #   and emits diagnostics on the shared currency when exceeded.
  class ResolveEmbeds
    DEFAULT_MAX_DEPTH = 2

    attr_reader :diagnostics

    def self.call(core, base_dir:, policy: CoreModel::AdoptionPolicy.new,
                  resolver: nil, max_depth: DEFAULT_MAX_DEPTH, diagnostics: nil,
                  context: Ceradoc.context)
      resolver = IncludeResolver.coerce(resolver, base_dir: base_dir, allow_unsafe: false)
      new(resolver: resolver, policy: policy, max_depth: max_depth,
          base_dir: base_dir, diagnostics: diagnostics, context: context).call(core)
    end

    def initialize(resolver:, policy:, max_depth:, base_dir:, diagnostics:,
                   context: Ceradoc.context)
      @resolver = resolver
      @policy = policy
      @max_depth = max_depth
      @base_dir = base_dir
      @diagnostics = diagnostics
      @context = context
    end

    def call(core)
      host_headings = collect_headings(core)
      embeds = collect_embeds(core)
      enforce_embed_cap(embeds)

      embeds.each do |embed|
        adopted = adopt(embed, host_headings, depth: 0)
        next unless adopted

        merge_metadata(core, adopted, keys: @policy.metadata_keys)
        replace_node(core, embed, adopted)
      end
      core
    end

    private

    def enforce_embed_cap(embeds)
      return unless @diagnostics
      return unless embeds.size > @policy.max_embeds

      embeds.drop(@policy.max_embeds).each do |embed|
        @diagnostics << Lint::Diagnostic.new(
          code: 'INC010', anchor: embed.target.to_s, severity: 'warning',
          message: "more than #{@policy.max_embeds} embed:: directive(s) per document " \
                   "(policy max_embeds=#{@policy.max_embeds})"
        )
      end
    end

    def adopt(embed, host_headings, depth:)
      raise IncludeNotFoundError, "embed depth exceeded (#{depth} >= #{@max_depth})" if depth >= @max_depth

      text = @resolver.call(target: embed.target, base_dir: @base_dir,
                            options: embed.options, context: { depth: depth })
      adopted = Pipeline.parse(text, format: format_for(embed.target))

      # The embedded document's header is NOT spliced: its selected
      # metadata merges through the policy, the rest of the header is
      # ignored; only the body children are adopted, with the policy's
      # clause dedup applied to the embedded document's top level.
      Array(adopted.children).reject do |child|
        child.is_a?(CoreModel::HeaderElement) ||
          (child.is_a?(CoreModel::SectionElement) && @policy.dedup_clauses &&
            host_headings.include?(child.title))
      end
    rescue IncludeNotFoundError => e
      @diagnostics&.<< Lint::Diagnostic.new(code: 'INC010', anchor: embed.target.to_s,
                                            severity: 'error', message: e.message)
      nil
    end

    # Host-header wins: only policy-selected keys absent from the host
    # document's attributes merge in from the adopted document's.
    def merge_metadata(host, adopted, keys:)
      return unless host.is_a?(CoreModel::DocumentElement) && adopted.is_a?(CoreModel::DocumentElement)
      return unless host.attributes.is_a?(CoreModel::Metadata) && adopted.attributes.is_a?(CoreModel::Metadata)

      keys.each do |key|
        next if host.attributes[key]

        value = adopted.attributes[key]
        host.attributes[key] = value if value
      end
    end

    def collect_headings(node, acc = [])
      containers_of(node).each do |child|
        acc << child.title if child.is_a?(CoreModel::SectionElement)
        collect_headings(child, acc)
      end
      acc
    end

    def collect_embeds(node, acc = [], depth: 0)
      return acc if depth > @max_depth

      containers_of(node).each do |child|
        acc << child if child.is_a?(CoreModel::Embed)
        collect_embeds(child, acc, depth: depth + 1)
      end
      acc
    end

    # Replace +embed+ (a node anywhere under +root+) with +adopted+.
    def replace_node(root, embed, adopted)
      each_container(root) do |node|
        children = node.children
        next unless children&.include?(embed)

        node.children = children.flat_map { |c| c.equal?(embed) ? adopted : [c] }
      end
    end

    def each_container(node, &)
      yield node if node.class.attributes.key?(:children)
      containers_of(node).each { |child| each_container(child, &) if child.is_a?(CoreModel::Base) }
    end

    def containers_of(node)
      return [] unless node.is_a?(CoreModel::Base) && node.class.attributes.key?(:children)

      Array(node.children)
    end

    def format_for(target)
      detected = @context.detect_format(target.to_s)
      return detected if detected && @context.parse_format?(detected) &&
                         !@context.binary_format?(detected)

      :asciidoc
    end
  end
end
