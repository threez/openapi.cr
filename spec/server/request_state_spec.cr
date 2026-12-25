require "../spec_helper"
require "../../src/openapi/server/request_state"

private class StateHolder
  include OpenAPI::Server::RequestState(String)

  getter request_states
end

describe OpenAPI::Server::RequestState do
  it "gives the value inside of the block only" do
    holder = StateHolder.new
    holder.request_state?.should be_nil
    expect_raises(KeyError, "no request state") { holder.request_state }
    holder.with_request_state("ada") { holder.request_state.size }.should eq(3)
    holder.request_state?.should be_nil
  end

  it "restores the value of an outer block, also after an exception" do
    holder = StateHolder.new
    holder.with_request_state("outer") do
      expect_raises(Exception, "boom") { holder.with_request_state("inner") { raise "boom" } }
      holder.request_state.should eq("outer")
    end
    holder.request_states.should be_empty
  end

  it "keeps the values of concurrent requests apart" do
    holder = StateHolder.new
    seen = Channel({String, String?}).new
    done = Channel(Nil).new
    names = %w[ada grace alan]
    names.each do |name|
      spawn do
        holder.with_request_state(name) do
          Fiber.yield
          spawn { seen.send({"spawned by #{name}", holder.request_state?}) }
          Fiber.yield
          seen.send({name, holder.request_state?})
        end
        done.send(nil)
      end
    end
    found = Array.new(names.size * 2) { seen.receive }.to_h
    names.each do |name|
      found[name].should eq(name)
      found["spawned by #{name}"].should be_nil
    end
    names.each { done.receive }
    holder.request_states.should be_empty
  end
end
