# ADR 014 — Body hook and request state for server handlers

## Status

Accepted

## Context

`around_action` ([ADR 013](013-client-and-server-extension-hooks.md)) wraps a whole operation. Two things handlers need
do not fit into it.

- **Lenient bodies.** Clients send what a specification does not allow: `null` for an empty list, no value for a field
  the server can derive. A handler could only replace `parse_json_body`, copy the parsing, and do the same for every
  other format. `around_action` does not know the type of the body.
- **Values found out per request.** `around_action` sees the HTTP context and can authenticate the user. The
  operations take typed arguments and no context, so they could not learn who that is. An instance variable is wrong:
  one handler serves many requests at the same time.

## Decision

- All helpers that parse a text body (JSON, YAML, XML, form) read it with one method, which calls
  `prepare_body(ctx, type, body : String) : String`. It returns the text as it is. An override gets the type the body
  is parsed as.
- `OpenAPI::Server::RequestState(T)` is a module a handler can include. `with_request_state(value) { }` binds a value
  to the current fiber for the time of the block; `request_state` and `request_state?` read it.

### Why text, not `JSON::Any`

A parsed value would force every JSON request to be parsed twice, also in the servers that do not override the hook,
and would not fit the other formats. An override that wants a structure parses the text itself.

### Why a module with a type argument

The value has the type the handler chose, without a cast. Servers that do not need it pay nothing. The values are kept
in the handler and not in a property added to `Fiber`, so two handlers in one program cannot get in each other's way.

## Consequences

- Regenerating is not necessary: both live in the runtime helpers.
- A fiber that an operation spawns has no request state; the operation passes the value on.
- Handlers that already override `parse_json_body` go on to work; their override does not call `prepare_body`.
