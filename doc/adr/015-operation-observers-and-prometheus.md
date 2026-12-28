# ADR 015 — Operation observers and Prometheus metrics

## Status

Accepted

## Context

Servers need metrics by operation: how many requests, how they ended and how long they took. A middleware in front of
the router knows the route at best, not the operation.

`around_action` ([ADR 013](013-client-and-server-extension-hooks.md)) knows the operation but does not fit either:

- The `rescue` clauses are outside of it, so it does not see the status of an answer to an exception.
- It belongs to the application. A handler that overrides it would have to remember to call the metrics too.

## Decision

- Generated routes run `around_action` and the `rescue` clauses in `observe_operation(operation, ctx) { }`. It tells the
  observers of the handler when an operation starts, and the status and duration when it is done.
- `OpenAPI::Server::Observer` is the interface, `add_operation_observer` registers one with a handler.
- `OpenAPI::PrometheusCollector` is an observer that exports metrics. It is in `openapi/prometheus`, which
  `require "openapi"` does not load, so the shard has no dependency on `prometheus`.

## Consequences

- Handlers have to be generated again to be observed. Those generated before go on to work.
- Generated code needs the version of the shard that has `observe_operation`.
- Without an observer an operation costs one comparison more.
- Requests that no operation matches never reach a handler. A middleware can count them, such as
  `Prometheus::Golden::Handler.mux`.
- The client is not observed. `perform_request` is the place to do that.
