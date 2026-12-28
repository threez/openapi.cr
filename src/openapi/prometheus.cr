require "prometheus"
require "../openapi"

# Exports the operations of generated server handlers as Prometheus metrics (ADR 015).
#
# This file is optional and needs the shard [prometheus](https://github.com/threez/prometheus.cr).
# Add it to the `shard.yml` of your application and require this file explicitly:
#
# ```
# require "openapi"
# require "openapi/prometheus"
#
# registry = Prometheus::Registry.new
# registry.register OpenAPI::PrometheusCollector.new(handler)
# ```
#
# It works for Mux and Kemal handlers that were generated with version 0.4.0 or later. Every
# series has the label `api`, with the name given to the handler. To export several, add them all
# to the same collector, as a registry accepts each metric name once.
#
# - `openapi_server_requests_total`: by `operation` and `status`, the HTTP status, or `aborted` if
#   an exception left the handler, e.g. because the client is gone
# - `openapi_server_request_duration_seconds`: by `operation`
# - `openapi_server_requests_in_flight`
#
# The labels come from the specification, so clients cannot create series. Requests that no
# operation matches do not reach the handler and are not counted.
class OpenAPI::PrometheusCollector
  include ::Prometheus::Collector

  # Upper bounds in seconds, from 1 ms to 30 s.
  BUCKETS = [0.001, 0.0025, 0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0, 10.0, 30.0]

  # Names of all exported metrics.
  NAMES = [
    "openapi_server_requests_total",
    "openapi_server_request_duration_seconds",
    "openapi_server_requests_in_flight",
  ]

  @handlers = {} of String => Server::Observable
  @lock = Mutex.new

  # Exports one handler.
  def self.new(handler : Server::Observable, name : String = "default", *, buckets : Array(Float64) = BUCKETS)
    collector = new(buckets: buckets)
    collector.add(handler, name)
    collector
  end

  # Exports the handlers that are added later.
  def initialize(*, buckets : Array(Float64) = BUCKETS)
    @requests = ::Prometheus::Counter.new("openapi_server_requests_total",
      "Requests that were answered.", ["api", "operation", "status"])
    @durations = ::Prometheus::Histogram.new("openapi_server_request_duration_seconds",
      "Time to answer a request.", ["api", "operation"], buckets)
    @in_flight = ::Prometheus::Gauge.new("openapi_server_requests_in_flight",
      "Requests that are being answered.", ["api"])
  end

  # Exports another handler. Raises `ArgumentError` if the handler or the name is already in use.
  def add(handler : Server::Observable, name : String) : Nil
    @lock.synchronize do
      if @handlers.has_key?(name) || @handlers.each_value.any?(&.same?(handler))
        raise ArgumentError.new("Handler #{name.inspect} is already exported")
      end
      @handlers[name] = handler
      handler.add_operation_observer(Probe.new(name, @requests, @durations, @in_flight.labels(name)))
    end
  end

  def family_names : Array(String)
    NAMES.dup
  end

  def collect : Array(::Prometheus::MetricFamily)
    @requests.collect + @durations.collect + @in_flight.collect
  end

  # :nodoc:
  # Receives what happens in one handler.
  class Probe
    include Server::Observer

    def initialize(@name : String, @requests : ::Prometheus::Counter, @durations : ::Prometheus::Histogram,
                   @in_flight : ::Prometheus::GaugeChild)
    end

    def operation_started(operation : Symbol) : Nil
      @in_flight.inc
    end

    def operation_finished(operation : Symbol, status : Int32?, elapsed : Time::Span) : Nil
      @in_flight.dec
      @requests.labels(@name, operation.to_s, status.try(&.to_s) || "aborted").inc
      @durations.labels(@name, operation.to_s).observe(elapsed.total_seconds)
    end
  end
end
