require "../spec_helper"
require "kemal"
require "../../src/openapi/server/mux_helpers"
require "../../src/openapi/server/kemal_helpers"

# Reads the parameter `p` of every kind and type through the private helpers.
module TypedParams
  def read(ctx, helper : String)
    {% begin %}
      case helper
      {% for source in %w[query header cookie] %}
        {% for type in %w[int32 int64 float32 float64 uuid] %}
          when "{{ source.id }}_{{ type.id }}" then {{ source.id }}_{{ type.id }}(ctx, "p")
        {% end %}
      {% end %}
      else raise "unknown helper #{helper}"
      end
    {% end %}
  end

  def limit(ctx)
    query_int32(ctx, "p", 20)
  end
end

class MuxTypedParams
  include OpenAPI::Server::MuxHelpers
  include TypedParams
end

class KemalTypedParams
  include OpenAPI::Server::KemalHelpers
  include TypedParams
end

private def context(source : String, value : String?) : HTTP::Server::Context
  headers = HTTP::Headers.new
  path = "/"
  if value
    case source
    when "query"  then path = "/?p=#{value}"
    when "header" then headers["p"] = value
    else               headers["Cookie"] = "p=#{value}"
    end
  end
  HTTP::Server::Context.new(HTTP::Request.new("GET", path, headers), HTTP::Server::Response.new(IO::Memory.new))
end

describe "typed parameters" do
  id = "a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11"
  {"mux" => MuxTypedParams.new, "kemal" => KemalTypedParams.new}.each do |framework, params|
    %w[query header cookie].each do |source|
      {"int32" => {"7", "abc"}, "int64" => {"7", "7x"}, "float32" => {"1.5", "1.5x"},
       "float64" => {"1.5", "x"}, "uuid" => {id, "no-uuid"}}.each do |type, (good, bad)|
        it "#{framework}: refuses a malformed #{type} #{source} parameter" do
          helper = "#{source}_#{type}"
          params.read(context(source, good), helper).to_s.should eq(good)
          params.read(context(source, nil), helper).should be_nil
          params.read(context(source, ""), helper).should be_nil
          expect_raises(OpenAPI::Server::BadRequest, "Invalid parameter p") { params.read(context(source, bad), helper) }
        end
      end
    end

    it "#{framework}: uses the default only for a parameter without a value" do
      params.limit(context("query", nil)).should eq(20)
      params.limit(context("query", "")).should eq(20)
      params.limit(context("query", "0")).should eq(0)
      expect_raises(OpenAPI::Server::BadRequest) { params.limit(context("query", "99999999999")) }
    end
  end
end
