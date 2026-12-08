require "rails_helper"

RSpec.describe "Embedded unknown question paths", :embedded_only, ccq_mode: :embedded, type: :request do
  let(:resource_id) { "test_resource_id" }
  let(:store) { instance_double(JourneyDataStore::RedisStore) }
  let(:session_data) { { "level_of_help" => "controlled", "immigration_or_asylum" => false, "client_age" => ClientAgeForm::STANDARD } }
  let(:exception_env) do
    {
      "action_dispatch.show_exceptions" => :all,
      "action_dispatch.show_detailed_exceptions" => false,
      "action_dispatch.log_rescued_responses" => false,
    }
  end
  let(:base_path) { "/cases/#{resource_id}/eligibility" }

  before do
    I18n.backend.store_translations(:en, layouts: { rcw: { service: { homepage_url: "/" } } })
    allow(ModeConfig).to receive(:embedded_layout).and_return("rcw/application")
    allow(JourneyDataStore::RedisStore).to receive(:new).and_return(store)
    allow(store).to receive_messages(read: session_data, read_header_username: nil, write: true)
    allow(Rails.application).to receive(:env_config).and_return(Rails.application.env_config.merge(exception_env))
  end

  [
    [:get, "about-client8484"],
    [:put, "about-client8484"],
    [:get, "about-client8484/check"],
    [:put, "about-client8484/check"],
  ].each do |verb, fragment|
    it "returns the embedded 404 page for #{verb.upcase} /#{fragment}" do
      public_send(verb, "#{base_path}/#{fragment}", env: exception_env)

      expect(response).to have_http_status(:not_found)
      expect(Nokogiri::HTML(response.body).at_css("h1").text).to eq("Page not found")
      expect(response.body).to include("moj-header")
    end
  end

  it "returns 404 without reading the journey session" do
    get "#{base_path}/about-client8484", env: exception_env

    expect(response).to have_http_status(:not_found)
    expect(store).not_to have_received(:read)
  end

  it "does not match step fragments that merely look like known ones" do
    get "#{base_path}/client-age-group-extra", env: exception_env

    expect(response).to have_http_status(:not_found)
  end

  it "still routes a known step fragment" do
    get "#{base_path}/#{Flow::Handler.url_fragment(:client_age)}", env: exception_env

    expect(response).not_to have_http_status(:not_found)
  end

  it "still routes a known step's change-answers path" do
    get "#{base_path}/#{Flow::Handler.url_fragment(:client_age)}/check", env: exception_env

    expect(response).not_to have_http_status(:not_found)
  end

  it "still routes the fixed paths ahead of the step catch-all" do
    get "#{base_path}/check-answers", env: exception_env

    expect(response).not_to have_http_status(:not_found)
  end
end
