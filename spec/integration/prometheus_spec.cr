require "../spec_helper"
require "kemal"
require "../../src/openapi/prometheus"
require "./generated/types"
require "./generated/server"
require "./generated/kemal_server"

# Operations that end in every way.
module MeasuredOperations
  def list_pets(limit : Int32? = nil) : {Petstore::Pets, {x_next: String?}}
    raise "unexpected" if limit == 13
    {[] of Petstore::Pet, {x_next: nil}}
  end

  def create_pets(body : Petstore::Pet) : Nil
  end

  def show_pet_by_id(pet_id : String) : Petstore::Pet
    raise Petstore::NotFoundError.new(Petstore::NotFoundError::Body.new(message: "not found")) if pet_id == "0"
    Petstore::Pet.new(id: 1_i64, name: pet_id)
  end
end

class MeasuredMuxHandler < Petstore::Handler
  include MeasuredOperations

  # Metrics must not depend on what an application does here.
  def around_action(operation : Symbol, context, & : -> Nil) : Nil
    if context.request.headers["X-Deny"]?
      context.response.status_code = 401
    else
      yield
    end
  end
end

class MeasuredKemalHandler < Petstore::Kemal::Handler
  include MeasuredOperations
end

class UnansweredHandler < MeasuredMuxHandler
  private def handle_exception(ctx, ex : Exception) : Nil
    raise ex
  end
end

private def value(collector, name : String, **labels) : Float64?
  expected = {"api" => "default"}
  labels.each { |key, label| expected[key.to_s] = label }
  collector.collect.each do |family|
    family.samples.each { |sample| return sample.value if sample.name == name && sample.labels.to_h == expected }
  end
  nil
end

private def context(method : String, path : String, body : String? = nil, deny = false) : HTTP::Server::Context
  headers = HTTP::Headers{"Content-Type" => "application/json"}
  headers["X-Deny"] = "1" if deny
  HTTP::Server::Context.new(HTTP::Request.new(method, path, headers, body), HTTP::Server::Response.new(IO::Memory.new))
end

private def check_metrics(collector, app : HTTP::Handler) : Nil
  app.call(context("GET", "/pets"))
  app.call(context("GET", "/pets?limit=13"))
  app.call(context("GET", "/pets?limit=many"))
  app.call(context("POST", "/pets", %({"id": 1, "name": "Rex"})))
  {"/pets/1", "/pets/2", "/pets/0"}.each { |path| app.call(context("GET", path)) }

  requests = "openapi_server_requests_total"
  value(collector, requests, operation: "list_pets", status: "200").should eq(1)
  # The specification of `list_pets` declares `Error` for 500, this one is not declared.
  value(collector, requests, operation: "list_pets", status: "500").should eq(1)
  value(collector, requests, operation: "list_pets", status: "400").should eq(1)
  value(collector, requests, operation: "create_pets", status: "201").should eq(1)
  value(collector, requests, operation: "show_pet_by_id", status: "200").should eq(2)
  value(collector, requests, operation: "show_pet_by_id", status: "404").should eq(1)
  value(collector, "openapi_server_request_duration_seconds_count", operation: "show_pet_by_id").should eq(3)
  value(collector, "openapi_server_requests_in_flight").should eq(0)
end

describe OpenAPI::PrometheusCollector do
  it "declares all metrics that it exports" do
    collector = OpenAPI::PrometheusCollector.new
    collector.collect.map(&.name).should eq(collector.family_names)
    Prometheus::Registry.new.register(collector)
  end

  it "exports the operations of a Mux handler" do
    handler = MeasuredMuxHandler.new
    router = Mux::Router.new
    handler.register(router)
    collector = OpenAPI::PrometheusCollector.new(handler)
    check_metrics(collector, router)

    router.call(context("GET", "/pets", deny: true))
    value(collector, "openapi_server_requests_total", operation: "list_pets", status: "401").should eq(1)
  end

  it "exports the operations of a Kemal handler" do
    handler = MeasuredKemalHandler.new
    collector = OpenAPI::PrometheusCollector.new(handler)
    routes = Kemal::RouteHandler::INSTANCE
    # Kemal has one router for the program, and other specs use the same paths.
    before = {routes.routes, routes.cached_routes}
    begin
      routes.routes = Radix::Tree(Kemal::Route).new
      routes.cached_routes = Kemal::LRUCache(String, Radix::Result(Kemal::Route)).new(16)
      handler.register
      check_metrics(collector, routes)
    ensure
      routes.routes, routes.cached_routes = before
    end
  end

  it "counts a request that an exception ended" do
    handler = UnansweredHandler.new
    router = Mux::Router.new
    handler.register(router)
    collector = OpenAPI::PrometheusCollector.new(handler)
    expect_raises(Exception, "unexpected") { router.call(context("GET", "/pets?limit=13")) }
    value(collector, "openapi_server_requests_total", operation: "list_pets", status: "aborted").should eq(1)
    value(collector, "openapi_server_requests_in_flight").should eq(0)
  end

  it "exports several handlers, each once" do
    handler = MeasuredMuxHandler.new
    collector = OpenAPI::PrometheusCollector.new(handler, "pets")
    collector.add(MeasuredKemalHandler.new, "old-pets")
    expect_raises(ArgumentError, "already exported") { collector.add(handler, "other") }
    expect_raises(ArgumentError, "already exported") { collector.add(MeasuredMuxHandler.new, "pets") }
    in_flight = collector.collect.find!(&.name.==("openapi_server_requests_in_flight"))
    in_flight.samples.map(&.labels).should eq([[{"api", "pets"}], [{"api", "old-pets"}]])
  end
end

private class SeenOperations
  include OpenAPI::Server::Observer

  getter operations = [] of Symbol

  def operation_finished(operation : Symbol, status : Int32?, elapsed : Time::Span) : Nil
    operations << operation
  end
end

describe "remove_operation_observer" do
  it "stops telling the observer" do
    handler = MeasuredMuxHandler.new
    router = Mux::Router.new
    handler.register(router)
    seen = SeenOperations.new
    handler.add_operation_observer(seen)
    router.call(context("GET", "/pets/1"))
    handler.remove_operation_observer(seen)
    router.call(context("GET", "/pets"))
    seen.operations.should eq([:show_pet_by_id])
  end
end
