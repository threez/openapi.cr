require "../spec_helper"
require "./generated/types"
require "./generated/server"

# Notes the name of the created pet and of the user that is logged in.
class NotingHandler < Petstore::Handler
  include OpenAPI::Server::RequestState(String)

  getter created = [] of String

  def around_action(operation : Symbol, context, & : -> Nil) : Nil
    with_request_state(context.request.headers["X-User"]? || "nobody") { yield }
  end

  def list_pets(limit : Int32? = nil) : {Petstore::Pets, {x_next: String?}}
    {[] of Petstore::Pet, {x_next: nil}}
  end

  def create_pets(body : Petstore::Pet) : Nil
    created << "#{request_state}: #{body.name}"
  end

  def show_pet_by_id(pet_id : String) : Petstore::Pet
    Petstore::Pet.new(id: 1_i64, name: pet_id)
  end

  # Clients of this server may leave the id out.
  private def prepare_body(ctx, type : T.class, body : String) : String forall T
    fields = JSON.parse(body).as_h
    fields["id"] ||= JSON::Any.new(0_i64) if type == Petstore::Pet
    fields.to_json
  end
end

class PlainHandler < Petstore::Handler
  def list_pets(limit : Int32? = nil) : {Petstore::Pets, {x_next: String?}}
    {[] of Petstore::Pet, {x_next: nil}}
  end

  def create_pets(body : Petstore::Pet) : Nil
  end

  def show_pet_by_id(pet_id : String) : Petstore::Pet
    Petstore::Pet.new(id: 1_i64, name: pet_id)
  end
end

class JSONErrorHandler < PlainHandler
  private def handle_exception(ctx, ex : Exception) : Nil
    ctx.response.status_code = ex.is_a?(OpenAPI::Server::BadRequest) ? 400 : 500
    ctx.response.print({error: ex.message}.to_json)
  end
end

class FailingHookHandler < PlainHandler
  private def prepare_body(ctx, type : T.class, body : String) : String forall T
    raise ArgumentError.new("secret")
  end
end

# The status and the body of the answer to `POST /pets`.
private def call(router : Mux::Router, body : String) : {Int32, String}
  io = IO::Memory.new
  request = HTTP::Request.new("POST", "/pets", HTTP::Headers{"Content-Type" => "application/json"}, body)
  response = HTTP::Server::Response.new(io)
  router.call(HTTP::Server::Context.new(request, response))
  response.close
  answer = HTTP::Client::Response.from_io(io.rewind)
  {answer.status_code, answer.body}
end

private def context(body : String, user : String? = nil) : HTTP::Server::Context
  headers = HTTP::Headers{"Content-Type" => "application/json"}
  headers["X-User"] = user if user
  HTTP::Server::Context.new(HTTP::Request.new("POST", "/pets", headers, body), HTTP::Server::Response.new(IO::Memory.new))
end

describe "extending a server handler" do
  it "prepares a body before it is parsed, and gives the operation the request's state" do
    handler = NotingHandler.new
    router = Mux::Router.new
    handler.register(router)
    router.call(context(%({"name": "Rex"}), "ada"))
    router.call(context(%({"id": 7, "name": "Goldie"})))
    handler.created.should eq(["ada: Rex", "nobody: Goldie"])
    handler.request_state?.should be_nil
  end

  it "answers 400 for a body that cannot be read, without details" do
    router = Mux::Router.new
    PlainHandler.new.register(router)
    ["", "{", "[]", %({"id": "x", "name": "Rex"}), %({"id": 1})].each do |body|
      call(router, body).should eq({400, "Invalid request body"})
    end
  end

  it "lets a handler answer in its own format" do
    router = Mux::Router.new
    JSONErrorHandler.new.register(router)
    call(router, "{").should eq({400, %({"error":"Invalid request body"})})
  end

  it "keeps an exception of prepare_body, which is no parse error" do
    router = Mux::Router.new
    FailingHookHandler.new.register(router)
    call(router, "{}").should eq({500, "Internal Server Error"})
  end
end
