# See reference_spec.cr: generate the code before the requires are resolved.
{{ `crystal run spec/integration/gen_regressions_tmp.cr` }}

require "../spec_helper"
require "log/spec"
require "kemal"
require "../tmp/types/regressions"
require "../tmp/clients/regressions"
require "../tmp/servers/regressions"
require "../tmp/kemal/regressions"

# The same operations for the Mux and the Kemal handler.
module RegressionOperations
  def get_thing(
    pet_name : String, mode : Regressions::Speed, num : Int32, id : UUID,
    limit : Int32? = nil, ref : UUID? = nil, verbose : Bool? = nil, since : Time? = nil, day : Time? = nil,
    ids : Array(Int32)? = nil, kind : Regressions::Kind? = nil, code : String? = nil,
    headers : {x_trace: UUID?, x_size: Regressions::XSize?}? = nil,
    cookies : {visitor: UUID?}? = nil,
  ) : Array(String)
    raise Regressions::GetThingError409.new(Regressions::GetThingError409::Body.new(reason: "taken")) if num == 409
    raise "connect to db.internal failed: password=secret" if num == 500
    raise Regressions::InvalidInput.new(Regressions::Problem::Body.new(message: "bad")) if num == 422
    errors = validate_get_thing_params(limit, code)
    [pet_name, mode.wire_value, num.to_s, id.to_s, ref.to_s, verbose.to_s, since.try(&.to_rfc3339).to_s,
     day.try(&.to_s("%F")).to_s, ids.to_s, kind.try(&.wire_value).to_s, headers.try(&.[:x_trace]).to_s,
     headers.try(&.[:x_size]).try(&.wire_value).to_s, cookies.try(&.[:visitor]).to_s, errors.size.to_s]
  end

  def load_image : IO::Memory
    IO::Memory.new("png")
  end
end

class RegressionMuxHandler < Regressions::Handler
  include RegressionOperations
end

class RegressionKemalHandler < Regressions::Kemal::Handler
  include RegressionOperations
end

private ID = UUID.new("a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11")

private def with_server(framework : String, & : HTTP::Client ->)
  router = if framework == "mux"
             Mux::Router.new.tap { |mux| RegressionMuxHandler.new.register(mux) }
           else
             RegressionKemalHandler.new.register unless Kemal::RouteHandler::INSTANCE.lookup_route("GET", "/image").found?
             Kemal::RouteHandler::INSTANCE
           end
  server = HTTP::Server.new([router] of HTTP::Handler)
  address = server.bind_unused_port
  spawn { server.listen }
  Fiber.yield
  http = HTTP::Client.new(address.address, address.port)
  yield http
ensure
  http.try &.close
  server.try &.close
end

describe "Generated code regressions" do
  %w[mux kemal].each do |framework|
    describe framework do
      it "passes parameters of every type from the client to the handler" do
        with_server(framework) do |http|
          Regressions::Client.new(http).get_thing("a b/ü?x=1#y", Regressions::Speed::Slow, 7, ID,
            limit: 5, ref: ID, verbose: false, since: Time.utc(2020, 1, 2, 3, 4, 5), day: Time.utc(2020, 1, 2),
            ids: [1, 2], kind: Regressions::Kind::Big,
            headers: {x_trace: ID, x_size: Regressions::XSize::Xl}, cookies: {visitor: ID})
            .should eq(["a b/ü?x=1#y", "slow", "7", ID.to_s, ID.to_s, "false", "2020-01-02T03:04:05Z",
                        "2020-01-02", "[1, 2]", "big", ID.to_s, "xl", ID.to_s, "0"])
        end
      end

      it "applies defaults and path-level constraints" do
        with_server(framework) do |http|
          result = Array(String).from_json(http.get("/things/x/fast/1/#{ID}?limit=6&code=a%232%2Fb").body)
          result[5].should eq("true")
          result[9].should eq("small")
          result.last.should eq("2")
          Array(String).from_json(http.get("/things/x/fast/1/#{ID}?code=a%23%7B11%7D%2Fb").body).last.should eq("0")
        end
      end

      it "answers with shared error responses" do
        with_server(framework) do |http|
          client = Regressions::Client.new(http)
          expect_raises(Regressions::GetThingError409) { client.get_thing("x", Regressions::Speed::Slow, 409, ID) }
          expect_raises(Regressions::InvalidInput) { client.get_thing("x", Regressions::Speed::Slow, 422, ID) }
        end
      end

      {
        "mode"  => "/things/x/warp/1/#{ID}",
        "num"   => "/things/x/fast/many/#{ID}",
        "id"    => "/things/x/fast/1/no-uuid",
        "limit" => "/things/x/fast/1/#{ID}?limit=abc",
        "ref"   => "/things/x/fast/1/#{ID}?ref=no-uuid",
        "since" => "/things/x/fast/1/#{ID}?since=yesterday",
        "ids"   => "/things/x/fast/1/#{ID}?ids=1&ids=two",
        "kind"  => "/things/x/fast/1/#{ID}?kind=tiny",
      }.each do |name, path|
        it "answers 400 for a malformed #{name} and names only the parameter" do
          with_server(framework) do |http|
            response = http.get(path)
            response.status_code.should eq(400)
            response.body.should eq("Invalid parameter #{name}")
          end
        end
      end

      it "logs an internal error and does not tell the client about it" do
        with_server(framework) do |http|
          ::Log.capture("openapi.server") do |logs|
            response = http.get("/things/x/fast/500/#{ID}")
            response.status_code.should eq(500)
            response.body.should eq("Internal Server Error")
            logs.check(:error, "GET /things/x/fast/500/#{ID} failed")
            logs.entry.exception.try(&.message).to_s.should contain("password=secret")
          end
        end
      end

      it "sends the declared type of a binary response" do
        with_server(framework) do |http|
          response = http.get("/image")
          response.content_type.should eq("image/png")
          response.body.should eq("png")
        end
      end
    end
  end

  it "keeps the text of the document out of the code" do
    %w[types clients servers kemal].each do |name|
      File.read("spec/tmp/#{name}/regressions.cr").should_not match(/^\s*raise "/m)
    end
  end

  it "matches a pattern that looks like an interpolation literally" do
    File.read("spec/tmp/clients/regressions.cr").should contain(%q(Regex.new("^a\#{1+1}/b$")))
  end

  it "applies typed defaults" do
    value = Regressions::Defaults.from_json("{}")
    value.at.should eq(Time.utc(2020, 1, 2, 3, 4, 5))
    value.day.should eq(Time.utc(2020, 1, 2))
    value.id.should eq(ID)
    value.link.should eq(URI.parse("http://localhost/"))
  end

  it "reads and writes a date without a time" do
    value = Regressions::Defaults.from_json(%({"birthDay":"2021-02-03"}))
    value.birth_day.should eq(Time.utc(2021, 2, 3))
    JSON.parse(value.to_json)["birthDay"].should eq("2021-02-03")
    JSON.parse(value.to_json)["day"].should eq("2020-01-02")
  end

  it "round-trips enum properties by their wire value" do
    ["Active", "Low", "BIG", "1.0", "a/b", "*"].each do |wire|
      json = {state: wire, level: 2, protocol: "1.0"}.to_json
      Regressions::Enums.from_json(json).to_json.should eq(json)
    end
    value = Regressions::Enums.from_json(%({"protocol":"Active"}))
    value.protocol.try(&.known?).should be_true
    value.protocol.try(&.v1_0?).should be_false
  end

  it "validates multipleOf on its own" do
    Regressions::Even.from_json(%({"n":3})).valid?.size.should eq(1)
  end

  it "inherits from a schema that would be a struct and sorts after it" do
    value = Regressions::Animals.from_json(%({"offset":2,"middle":"m","items":["cat"]}))
    value.should be_a(Regressions::Page)
    value.offset.should eq(2)
    value.items.should eq(["cat"])
  end

  it "accepts a missing optional property with an enum of booleans" do
    Regressions::Consent.from_json("{}").valid?.should be_empty
    Regressions::Consent.from_json(%({"accepted":false})).valid?.size.should eq(1)
  end

  it "requires what array items need" do
    Regressions::Lists.from_json(%({"ids":["#{ID}"],"links":["http://localhost/"]})).ids.should eq([ID])
  end
end
