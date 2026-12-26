# frozen_string_literal: true

require 'etc'

module Ceradoc
  # Parallel corpus conversion across Ractors (#674).
  #
  # A batch converts many inputs through one `from`/`to` lane and returns
  # one {Result} per input, in input order. Parallelism is Ractors: every
  # worker builds its own {Context} from a frozen {Recipe} of the
  # caller's Context, so no operating state crosses a Ractor boundary
  # (the context-enclosure architecture). A failing input becomes a
  # Result carrying `error`; a batch never raises out of one input.
  #
  # Execution is parallel only when it can be — Ractor available on this
  # platform, the caller on the main Ractor, two or more workers and
  # parallel inputs, and a Context a worker can replicate (no hooks, no
  # format outside the built-in catalog). Otherwise the same inputs run
  # sequentially on the caller's own Context; the results are identical.
  #
  # Inputs that need the main Ractor — HTML rendering (Liquid), DOCX
  # save-to-file, Markdown schema generation; see
  # docs/_references/limitations.adoc — are matched by
  # `main_ractor_only:` and converted on the caller Ractor.
  #
  # @example Corpus conversion
  #   inputs = Dir['docs/*.md'].sort.map { |path| Ceradoc::Batch::Input.new(path: path) }
  #   results = Ceradoc::Batch.new(workers: 4).convert_all(inputs, from: :markdown, to: :asciidoc)
  #   results.each { |result| warn result.error if result.error }
  class Batch
    autoload :Input, "#{__dir__}/batch/input"
    autoload :Recipe, "#{__dir__}/batch/recipe"
    autoload :Result, "#{__dir__}/batch/result"
    autoload :Worker, "#{__dir__}/batch/worker"

    # Formats converted on the caller Ractor by default: HTML rendering
    # goes through Liquid, which cannot run in a non-main Ractor. Add
    # +:docx+ when the options write a package to a file, and pass a
    # Proc rule for anything else.
    DEFAULT_MAIN_RACTOR_ONLY = %i[html htm].freeze

    # The failure of an input no worker could take.
    NO_WORKER = 'no worker Ractor could convert this input'
    private_constant :NO_WORKER

    # @return [Ceradoc::Context] the Context caller-Ractor inputs convert on
    attr_reader :context
    # @return [Integer] the maximum number of worker Ractors
    attr_reader :workers
    # @return [Symbol, nil] how the last batch ran: :parallel when worker
    #   Ractors converted, :sequential when the caller converted everything
    attr_reader :execution

    # @param context [Ceradoc::Context] the Context a worker replicates from a Recipe
    # @param workers [Integer, nil] worker ceiling, nil for the processor count;
    #   the batch runs `min(workers, parallel inputs)`
    def initialize(context: Ceradoc.context, workers: nil)
      @context = context
      @workers = workers ? [workers.to_i, 1].max : Etc.nprocessors
      @execution = nil
    end

    # Convert every input through the `from`/`to` lane.
    #
    # @param inputs [Array<Batch::Input, String, Hash>] inputs, in result order;
    #   a String is a path, a Hash carries {Input} constructor keywords
    # @param from [Symbol, nil] source format; an input's `format` overrides it,
    #   nil detects from each path
    # @param to [Symbol] target format
    # @param main_ractor_only [Array<Symbol, String, Proc>] inputs to convert on the
    #   caller Ractor: a format name matches the batch source format, the input's
    #   own format, the format detected from its path or the target format;
    #   a Proc receives `(input, to)`
    # @param options [Hash] batch-wide conversion options; an input's own override them
    # @return [Array<Result>] one per input, in input order
    def convert_all(inputs, from:, to:, main_ractor_only: DEFAULT_MAIN_RACTOR_ONLY, **options)
      inputs = inputs.map { |input| Input.coerce(input) }
      results = Array.new(inputs.size)
      load_worker_dependencies

      recipe = Recipe.build(context, from: from, to: to, options: options)
      local, parallel = partition(inputs, from: from, to: to, rules: Array(main_ractor_only))
      @execution = :sequential
      if recipe && parallelizable?(parallel)
        @execution = :parallel if run_parallel_or_locally(parallel, recipe, inputs, results,
                                                          from: from, to: to, options: options)
      else
        local.concat(parallel.map(&:first))
      end

      caller_recipe = Recipe.new(from: from, to: to, options: options)
      local.each { |index| results[index] = Worker.convert(context, caller_recipe, inputs[index]) }
      results
    end

    private

    # True when worker Ractors converted the inputs. Only reached with
    # Ractor defined, so Ractor::Error is the one rescue that matters:
    # no worker could start on this runtime, or a worker died on a
    # non-StandardError — whatever has no result yet, the caller converts.
    def run_parallel_or_locally(items, recipe, inputs, results, from:, to:, options:)
      run_parallel(items, recipe, inputs, results)
      true
    rescue Ractor::Error
      convert_all_locally(inputs, results, from: from, to: to, options: options)
      false
    end

    # Ruby 3.3 refuses autoload from a non-main Ractor: resolve the
    # constants a worker reaches before any worker starts.
    def load_worker_dependencies
      Result.name
      Lint::Diagnostic.name
    end

    def parallelizable?(parallel)
      ractors_usable? && workers > 1 && parallel.size > 1
    end

    # Ractor must exist, the caller must be the main Ractor (a worker
    # Ractor is itself a pool member, and cannot replicate hooks), and the
    # platform must support Ractors — Windows Ruby does not (the Ractor
    # conformance spec skips it too).
    def ractors_usable?
      return false unless defined?(::Ractor)
      return false if /mingw|mswin|windows/.match?(RUBY_PLATFORM)

      RactorSupport.main_ractor?
    end

    # Split the inputs into caller-Ractor and worker indexes. An input
    # a Ractor cannot receive (options holding a Proc or an IO) stays on
    # the caller too.
    def partition(inputs, from:, to:, rules:)
      local, parallel = inputs.each_index.partition do |index|
        main_ractor_only?(inputs[index], from, to, rules) || !shareable?(inputs[index])
      end
      [local, parallel.map { |index| [index, inputs[index]] }]
    end

    # A format-name rule matches the batch source format, an input's own
    # format, the format detected from its path, or the target format.
    def main_ractor_only?(input, from, to, rules)
      formats = [from, input.format, to, input.path && context.detect_format(input.path)]
                .compact.map { |format| context.normalize_format(format) }
      rules.any? do |rule|
        rule.is_a?(Proc) ? rule.call(input, to) : formats.include?(context.normalize_format(rule))
      end
    end

    def shareable?(input)
      !defined?(::Ractor) || ::Ractor.shareable?(input)
    end

    # Dynamic dispatch over a pool of workers: every worker gets one
    # input at a time and the next input goes to whichever worker
    # reports a result, so a slow document never stalls a queue. Results
    # assemble by input index, whatever order they complete in.
    def run_parallel(items, recipe, inputs, results)
      count = [workers, items.size].min
      pool, port = Worker.start(count, recipe)
      idle = (0...count).to_a
      pending = items.dup
      in_flight = {}

      until pending.empty? && in_flight.empty?
        while (worker_index = idle.shift) && (item = pending.shift)
          in_flight[worker_index] = item.first
          next if Worker.dispatch(pool[worker_index], item.first, item.last)

          in_flight.delete(worker_index)
          results[item.first] = failure(inputs[item.first], NO_WORKER)
        end
        break if in_flight.empty?

        ready_index, message = receive(port, in_flight, pool)
        worker_index, input_index, payload = message
        if message.is_a?(Array) && !input_index.nil?
          in_flight.delete(worker_index)
          results[input_index] = payload
          idle << worker_index
        else
          # The worker could not start (reported, never reused) or ended
          # without a result: its input fails instead of stalling.
          index = in_flight.delete(ready_index || worker_index)
          results[index] = failure(inputs[index], NO_WORKER) if index
        end
      end
      fail_remaining(pending, in_flight, inputs, results, NO_WORKER)
    ensure
      Worker.stop(pool) if pool
    end

    # The next worker message: over the shared port where the runtime
    # has one (Ruby 3.5+), otherwise from whichever busy worker yields.
    # Returns the worker's pool index (nil for a port message, which
    # names its sender itself) and the message.
    def receive(port, in_flight, pool)
      channels = [port, *in_flight.keys.map { |index| pool[index] }].compact
      ready, message = Ractor.select(*channels)
      ready_index = port && ready.equal?(port) ? nil : pool.index(ready)
      [ready_index, message]
    end

    def fail_remaining(pending, in_flight, inputs, results, message)
      (in_flight.values + pending.map(&:first)).each do |index|
        results[index] ||= failure(inputs[index], message)
      end
    end

    def failure(input, message) = Result.record(input) { raise Error, message }

    def convert_all_locally(inputs, results, from:, to:, options:)
      recipe = Recipe.new(from: from, to: to, options: options)
      inputs.each_with_index do |input, index|
        results[index] ||= Worker.convert(context, recipe, input)
      end
      results
    end
  end
end
