module OpenAPI
  module Server
    # Learns about every operation a generated handler runs, e.g. to export metrics (see
    # `OpenAPI::PrometheusCollector`). Add it with `add_operation_observer` of the handler.
    #
    # The methods run in the fiber of the request, with several threads also at the same time. They
    # must return quickly and must not raise.
    module Observer
      # Before `around_action`.
      def operation_started(operation : Symbol) : Nil
      end

      # After the answer was written, also if it tells an error. *status* is `nil` if an exception
      # left the handler, e.g. because the client is gone.
      def operation_finished(operation : Symbol, status : Int32?, elapsed : Time::Span) : Nil
      end
    end

    # Included in `Helpers`, apart from it as all of this is about observers.
    module Observable
      # Replaced as a whole, so that requests can read it without a lock.
      @operation_observers = [] of Observer
      @operation_observers_lock = Mutex.new

      # Tells *observer* about all operations from now on.
      def add_operation_observer(observer : Observer) : Nil
        @operation_observers_lock.synchronize { @operation_observers += [observer] }
      end

      def remove_operation_observer(observer : Observer) : Nil
        @operation_observers_lock.synchronize do
          @operation_observers = @operation_observers.reject(&.same?(observer))
        end
      end

      # Generated routes run everything in this block, also `around_action` and the answer to an
      # exception.
      private def observe_operation(operation : Symbol, ctx, & : -> _) : Nil
        observers = @operation_observers
        if observers.empty?
          yield
          return
        end

        observers.each(&.operation_started(operation))
        started = clock
        status = nil
        begin
          yield
          status = ctx.response.status_code
        ensure
          elapsed = clock - started
          observers.each(&.operation_finished(operation, status, elapsed))
        end
      end

      private def clock
        {% if compare_versions(Crystal::VERSION, "1.19.0") >= 0 %}
          Time.instant
        {% else %}
          Time.monotonic
        {% end %}
      end
    end
  end
end
