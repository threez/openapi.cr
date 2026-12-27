require "../spec_helper"
require "../../src/openapi/multipart/serializable"
require "../../src/openapi/macro/union"

module UnionMacroSpec
  class Cat
    include OpenAPI::Multipart::Serializable
    getter kind : String
    getter lives : Int32

    def initialize(@kind : String, @lives : Int32)
    end
  end

  class Dog
    include OpenAPI::Multipart::Serializable
    getter kind : String
    getter tricks : Array(String)

    def initialize(@kind : String, @tricks : Array(String))
    end
  end

  openapi_union Tagged, {Cat, Dog}, discriminator: "kind", mapping: {"cat" => Cat, "dog" => Dog}, json: false, multipart: true
end

private def multipart_request(fields : Hash(String, String)) : HTTP::Request
  io = IO::Memory.new
  builder = HTTP::FormData::Builder.new(io, "boundary")
  fields.each { |name, value| builder.field(name, value) }
  builder.finish
  HTTP::Request.new("POST", "/", HTTP::Headers{"Content-Type" => builder.content_type}, io.to_s)
end

describe "openapi_union" do
  it "reads a discriminated union from a multipart body" do
    value = UnionMacroSpec::Tagged.from_multipart(multipart_request({"kind" => "cat", "lives" => "9"})).value
    value.should be_a(UnionMacroSpec::Cat)
    value.as(UnionMacroSpec::Cat).lives.should eq(9)
  end
end
