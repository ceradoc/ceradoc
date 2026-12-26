# frozen_string_literal: true

module Ceradoc
  class Batch
    # The worker side of a batch: the Ractor body, the message protocol
    # with the caller, and the per-input conversion both sides run.
    #
    # Each worker builds its own {Context} from the frozen {Recipe} —
    # never shares the caller's — then serves one input per message
    # until the caller sends {STOP}, reporting every {Result} as it
    # completes. Nothing mutable crosses a boundary: the Recipe and the
    # Input are shareable, the Result leaves as a copy, and the native
    # engine handle a conversion uses is Ractor-local
    # ({Ceradoc::Native} keeps one per Ractor).
    #
    # Results stream over a +Ractor::Port+ (Ruby 3.5+) or, on Ruby 3.3
    # and 3.4 where no Port exists, over +Ractor.yield+ with the caller
    # selecting on the busy workers.
    #
    # Message protocol, caller -> worker: +[input_index, Input]+ or
    # +STOP+. Worker -> caller: +[worker_index, input_index, Result]+,
    # or +[worker_index, nil, "ErrorClass: message"]+ when the worker
    # could not start at all.
    module Worker
      # The sentinel that ends a worker's serve loop.
      STOP = :ceradoc_batch_worker_stop

      class << self
        # Start +count+ workers in the caller Ractor.
        #
        # @param count [Integer] number of worker Ractors
        # @param recipe [Recipe] the shareable context snapshot
        # @return [Array<Ractor>, Ractor::Port, nil] the workers and the shared results port
        def start(count, recipe)
          port = defined?(::Ractor::Port) ? ::Ractor::Port.new : nil
          workers = Array.new(count) do |index|
            ::Ractor.new(recipe, port, index) do |r, p, i|
              Ceradoc::Batch::Worker.run(r, p, i)
            end
          end
          [workers, port]
        end

        # Send one input to +worker+.
        #
        # @param worker [Ractor]
        # @param index [Integer] the input's position in the batch
        # @param input [Input]
        # @return [Boolean] false when the worker no longer takes messages
        def dispatch(worker, index, input)
          worker << [index, input]
          true
        rescue ::Ractor::ClosedError
          false
        end

        # End every worker's serve loop.
        #
        # @param workers [Array<Ractor>]
        def stop(workers)
          workers.each do |worker|
            worker << STOP
          rescue ::Ractor::ClosedError
            nil
          end
        end

        # The Ractor body: build a Context from the recipe, then
        # convert one input per message until STOP. A startup failure is
        # reported as a worker-level message so the caller can fall
        # back instead of waiting for a result that never comes.
        #
        # @param recipe [Recipe]
        # @param port [Ractor::Port, nil] shared results port, nil before Ruby 3.5
        # @param worker_index [Integer] this worker's position in the pool
        def run(recipe, port, worker_index)
          context = Ceradoc::Context.new(config: Configurable::Configuration.new(recipe.config_options))
          loop do
            message = ::Ractor.receive
            break if message.equal?(STOP)

            index, input = message
            deliver(port, [worker_index, index, convert(context, recipe, input)])
          end
        rescue StandardError => e
          deliver(port, [worker_index, nil, "#{e.class}: #{e.message}"])
        end

        # Convert one {Input} on +context+ and record the outcome.
        # Runs in a worker Ractor and on the caller Ractor alike (the
        # caller converts main-Ractor-only inputs itself), so the two
        # paths produce identical results.
        #
        # @param context [Ceradoc::Context] the Context to convert on
        # @param recipe [Recipe] the batch lane (from/to, batch options)
        # @param input [Input]
        # @return [Result]
        def convert(context, recipe, input)
          Result.record(input) do
            source = input.format || recipe.from || detect_format(context, input)
            raise Error, "Could not determine format for: #{input.anchor}" unless source

            options = recipe.options.merge(input.options)
            if input.path && context.binary_format?(source)
              context.convert_file(input.path, to: recipe.to, from: source, **options)
            else
              text = input.text || read(input.path)
              context.convert(text, from: source, to: recipe.to, **options)
            end
          end
        end

        private

        def deliver(port, message)
          port ? port << message : ::Ractor.yield(message)
        end

        def detect_format(context, input)
          input.path && context.detect_format(input.path)
        end

        def read(path)
          raise FileNotFoundError, path unless File.exist?(path)

          File.read(path)
        end
      end
    end
  end
end
