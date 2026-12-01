require "rails_helper"

RSpec.describe EmbeddedExceptionsApp, :embedded_only, ccq_mode: :embedded do
  let(:env) { { "PATH_INFO" => "/500" } }
  let(:routes) { double(call: routes_response) }
  let(:fallback) { double(call: [500, {}, %w[static]]) }
  let(:app) { described_class.new(routes, fallback:) }
  let(:routes_response) { [500, {}, %w[dynamic]] }

  it "returns the routed response when a route matches" do
    expect(app.call(env)).to eq(routes_response)
    expect(fallback).not_to have_received(:call)
  end

  context "when no route matches" do
    let(:routes_response) { [404, { "X-Cascade" => "pass" }, ["Not Found"]] }

    it "falls back to the static pages" do
      expect(app.call(env)).to eq([500, {}, %w[static]])
    end
  end

  context "when the routed page raises" do
    before { allow(routes).to receive(:call).and_raise(StandardError) }

    it "falls back to the static pages" do
      expect(app.call(env)).to eq([500, {}, %w[static]])
    end
  end
end
