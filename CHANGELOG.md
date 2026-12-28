# Changelog

All notable changes to this project are documented here. Format loosely
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions
follow `shard.yml`'s own `version:` field (synced via `make version`, then
tagged via `make tag`).

## [Unreleased]

## [0.4.0] - 2026-12-28

- Prometheus metrics (opt-in): `require "openapi/prometheus"` and register `OpenAPI::PrometheusCollector.new(handler)`. It exports requests by operation and status, durations and requests in flight, for Mux and Kemal handlers. Needs the shard [prometheus](https://github.com/threez/prometheus.cr) and Crystal >= 1.22.
- New method `add_operation_observer` in handlers, with `OpenAPI::Server::Observer`, for other kinds of monitoring.

  **Generate your handlers again** to use either of them. Handlers generated before go on to work, but report nothing. The generated code needs this version of the shard.

## [0.3.0] - 2026-12-28

- **Security:** handlers no longer send the message of an unexpected exception to the client. The answer is `500` with the text `Internal Server Error`; the exception goes to the log `openapi.server`.
- A malformed request body or parameter is answered with `400` instead of `500`. The text names the parameter but no details.
- A malformed number or UUID in a query, header or cookie is answered with `400` too. It was ignored: `?limit=abc` was handled as if there was no `limit`. An empty value (`?limit=`) still counts as not sent.
- New hook `handle_exception(ctx, ex)` in handlers, to answer in another format.

  **Generate your handlers again** to get these changes. Whatever `around_action` or an operation raises to tell the client something must be an error the specification declares, or be answered in `handle_exception`.

## [0.2.0] - 2026-12-27

- Fixed enum properties: inside an object or array an `openapi_enum` was read by its member name instead of its wire value. Integer enums and values such as `1.0` or `a/b` could not be read at all.
- Fixed the wire value of mixed-case enum values: `Active` was sent as `active`. Generate your code again to get this fix.
- `from_wire` and `from_yaml` of an enum take quotes in the text literally.
- `openapi_extensible_enum` accepts values that start with a digit (the predicate of `1.0` is `v1_0?`).
- **Security:** a line break in a title or summary, or `#{...}` in a `pattern`, no longer ends up as code in the generated files.
- Error responses declared with `$ref: "#/components/responses/..."` compile when the response has no body, an inline schema or a name such as `not_found`.
- **Security:** clients percent-encode path parameters. A value with `/`, `?` or `#` changed the URL of the request. Mux handlers decode them.
- Clients send enum, `date-time` and `date` parameters in their wire format in paths, headers, cookies and queries (`/x/slow` instead of `/x/Slow`).
- Handlers accept UUID, `date-time`, `date`, URI, enum (also by `$ref`) and typed array parameters; many of them did not compile. Kemal handlers with a numeric path parameter compile too. The generated code needs this version of the shard.
- A boolean query parameter with the default `true` can be set to `false`, and defaults of enum parameters are applied.
- Mux handlers accept path parameters with a dash in their name.
- Handlers have a `validate_..._params` method for constraints of path-level parameters.
- Handlers send binary and other raw responses with their declared media type instead of `text/plain`.
- `openapi_union` reads a union with a discriminator from a multipart body.
- Types compile with defaults for `date-time`, `date`, `uuid` and `uri` properties, with arrays of `uuid` or `uri`, and with `multipleOf`, `uniqueItems`, `minProperties`, `maxProperties` or a boolean `enum` as the only constraint.
- Properties with `format: date` are read and written as a date (`2026-12-27`). Reading raised an error, writing sent a `date-time`.
- An optional property with an `enum` of booleans is valid when it is missing.
- A class that inherits by `allOf` compiles when its parent has only required properties or a name that sorts after its own.
- Enum values without letters or digits, such as `*`, get a valid member name (`V_`).

## [0.1.8] - 2026-12-25

- Server handlers: `prepare_body` changes the text of a request body before it is parsed.
- Server handlers: `OpenAPI::Server::RequestState(T)` hands operations a value that `around_action` found out (e.g. the authenticated user).

## [0.1.3] - 2026-10-11

- Upgraded `ameba` dev dependency from `~> 1.6.0` to `~> 1.7.0`.
- Refreshed `crystina` and `mux` dependencies (no public API changes).
- Fixed `.ameba.yml`: the custom top-level `Excluded:` list was overriding
  ameba's built-in `lib` exclusion, causing vendored dependency sources to be
  linted; `lib` was added back to `Excluded`.
- Fixed ameba 1.7.0 violations in source: converted multi-line curly-brace
  blocks to `do`...`end` (`Style/MultilineCurlyBlock`), removed a redundant
  `else nil` branch in a `case` expression (`Lint/ElseNil`), and removed
  stale `# ameba:disable Lint/UselessAssign` comments in
  `spec/macro/exception_spec.cr` that ameba 1.7.0 no longer requires
  (`Lint/UnneededDisableDirective`). Ameba's `--fix` auto-corrected the bulk
  of other new violations (`Style/RedundantNilInControlExpression`,
  `Lint/WhitespaceAroundMacroExpression`, `Style/PercentLiteralDelimiters`,
  `Style/HeredocIndent`, `Lint/SpecEqWithBoolOrNilLiteral`,
  `Lint/Formatting`, `Style/VerboseNilType`, `Style/RedundantBegin`).
- CI: added an explicit "Build ameba" step (`shards build ameba`) between
  `shards install` and the ameba lint step, since ameba 1.7.0 no longer ships
  a `postinstall`/`executables` build hook in its `shard.yml`.
- Makefile: `lib/ameba/bin/ameba` target now also runs
  `shards build ameba`, for the same reason.
