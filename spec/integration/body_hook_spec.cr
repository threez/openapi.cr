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
end
