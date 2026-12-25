module OpenAPI
  module Server
    # A value of type *T* that belongs to the request a handler works on, e.g. the authenticated
    # user. The generated operations take typed arguments only; this gives them what
    # `around_action` learned from the HTTP context:
    #
    # ```
    # class PetHandler < Petstore::Handler
    #   include OpenAPI::Server::RequestState(User)
    #
    #   def around_action(operation : Symbol, context, & : -> Nil) : Nil
    #     with_request_state(authenticate(context.request)) { yield }
    #   end
    #
    #   def list_pets(limit : Int32? = nil)
    #     pets_of(request_state)
    #   end
    # end
    # ```
    #
    # The value is bound to the fiber that runs the block, so requests served at the same time do
    # not see each other's. A fiber the operation spawns has none: pass the value to it.
    module RequestState(T)
      @request_states = {} of Fiber => T
      @request_states_lock = Mutex.new

      # Runs the block with *value* as `request_state`. Afterwards the one from before is back.
      def with_request_state(value : T, & : -> U) : U forall U
        fiber = Fiber.current
        before = @request_states_lock.synchronize do
          kept = @request_states.has_key?(fiber) ? {@request_states[fiber]} : nil
          @request_states[fiber] = value
          kept
        end
        begin
          yield
        ensure
          @request_states_lock.synchronize do
            before ? (@request_states[fiber] = before[0]) : @request_states.delete(fiber)
          end
        end
      end

      # The value of the current request; raises `KeyError` outside of `with_request_state`.
      def request_state : T
        @request_states_lock.synchronize do
          @request_states.fetch(Fiber.current) { raise KeyError.new("no request state in this fiber") }
        end
      end

      # The value of the current request, or `nil` outside of `with_request_state`.
      def request_state? : T?
        @request_states_lock.synchronize { @request_states[Fiber.current]? }
      end
    end
  end
end
