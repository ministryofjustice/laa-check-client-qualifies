require "rails_helper"

RSpec.describe "embedded journey cache partitioning", :embedded_only, ccq_mode: :embedded, type: :request do
  let(:resource_id) { "test_resource_id" }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:host_service_client) { instance_double(HostServiceClient) }

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("HOST_SERVICE_SESSION_COOKIES", "").and_return("service.sid")
    allow(Rails).to receive(:cache).and_return(cache)
    allow(HostServiceClient).to receive(:new).and_return(host_service_client)
    allow(host_service_client).to receive(:load) do |**kwargs|
      cookies = kwargs.fetch(:cookies)
      client_age = cookies.include?("user-a") ? ClientAgeForm::OVER_60 : ClientAgeForm::UNDER_18
      username = cookies.include?("user-a") ? "provider.one@example.test" : "provider.two@example.test"
      double(status: 200, body: { "data" => { "client_age" => client_age }, "user" => { "username" => username } }.to_json)
    end
    allow(host_service_client).to receive(:save).and_return(double(status: 200))
  end

  it "keeps two users' journeys separate for the same resource" do
    get "/cases/#{resource_id}/eligibility", headers: { "Cookie" => "service.sid=user-a" }
    expect(response).to be_redirect

    get "/cases/#{resource_id}/eligibility", headers: { "Cookie" => "service.sid=user-b" }
    expect(response).to be_redirect

    expect(cache.read(JourneyDataStore::RedisStore.new(resource_id, "user-a").send(:cache_key))).to include(
      "client_age" => ClientAgeForm::OVER_60,
    )
    expect(cache.read(JourneyDataStore::RedisStore.new(resource_id, "user-b").send(:cache_key))).to include(
      "client_age" => ClientAgeForm::UNDER_18,
    )
  end

  it "deletes only the completing user's journey" do
    first_store = JourneyDataStore::RedisStore.new(resource_id, "user-a")
    second_store = JourneyDataStore::RedisStore.new(resource_id, "user-b")
    first_store.write({ "client_age" => ClientAgeForm::OVER_60 })
    second_store.write({ "client_age" => ClientAgeForm::UNDER_18 })
    first_store.write_header_username("provider.one@example.test")
    second_store.write_header_username("provider.two@example.test")

    post "/cases/#{resource_id}/eligibility/complete", headers: { "Cookie" => "service.sid=user-a" }

    expect { first_store.read }.to raise_error(JourneyDataStore::KeyNotFound)
    expect(first_store.read_header_username).to be_nil
    expect(second_store.read).to include("client_age" => ClientAgeForm::UNDER_18)
    expect(second_store.read_header_username).to eq("provider.two@example.test")
    expect(host_service_client).not_to have_received(:save)
  end

  context "with a host layout that renders account metadata" do
    let(:question_path) { "/cases/#{resource_id}/eligibility/client-age-group" }
    let(:headers) { { "Cookie" => "service.sid=user-a" } }

    before do
      I18n.backend.store_translations(:en, layouts: { rcw: { service: { homepage_url: "/" } } })
      allow(ModeConfig).to receive(:embedded_layout).and_return("rcw/application")
      # Without a prefilled client age the landing redirects once, straight to a page that renders.
      allow(host_service_client).to receive(:load) do |**kwargs|
        username = kwargs.fetch(:cookies).include?("user-a") ? "provider.one@example.test" : "provider.two@example.test"
        double(status: 200, body: { "user" => { "username" => username } }.to_json)
      end
    end

    after { I18n.reload! }

    def open_question_page(request_headers = headers)
      get "/cases/#{resource_id}/eligibility", headers: request_headers
      expect(response).to redirect_to(question_path)
      follow_redirect!(headers: request_headers)
      expect(response).to have_http_status(:ok)
    end

    it "shows each current user's plain-text label after redirect and reload" do
      { "user-a" => "provider.one@example.test", "user-b" => "provider.two@example.test" }.each do |session_id, username|
        open_question_page({ "Cookie" => "service.sid=#{session_id}" })

        label = Nokogiri::HTML(response.body).at_css(".embedded-header__username")
        expect(label.text).to eq(username)
      end
    end

    it "renders an HTML-looking label as escaped plain text" do
      allow(host_service_client).to receive(:load).and_return(
        double(status: 200, body: { "user" => { "username" => "<strong>provider.one</strong>" } }.to_json),
      )

      open_question_page

      item = Nokogiri::HTML(response.body).at_css(".embedded-header__username")
      expect(item.text).to eq("<strong>provider.one</strong>")
      expect(item.element_children).to be_empty
    end

    it "omits the header username when the host response has none" do
      allow(host_service_client).to receive(:load).and_return(double(status: 200, body: {}.to_json))

      open_question_page

      expect(Nokogiri::HTML(response.body).at_css(".embedded-header__username")).to be_nil
    end
  end
end
