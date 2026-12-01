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

    expect(response).to redirect_to("/cases/#{resource_id}/task-list")
    expect { first_store.read }.to raise_error(JourneyDataStore::KeyNotFound)
    expect(first_store.read_header_username).to be_nil
    expect(second_store.read).to include("client_age" => ClientAgeForm::UNDER_18)
    expect(second_store.read_header_username).to eq("provider.two@example.test")
    expect(host_service_client).to have_received(:save).with(
      application_id: resource_id,
      eligibility_assessment: { "client_age" => ClientAgeForm::OVER_60 },
      cookies: anything,
    )
  end

  it "does not include display metadata in calculation input" do
    store = JourneyDataStore::RedisStore.new(resource_id, "user-a")
    answers = { "client_age" => ClientAgeForm::STANDARD, "level_of_help" => "controlled" }
    store.write(answers)
    store.write_header_username("provider.one@example.test")
    allow(CfeService).to receive(:call).and_return({})

    post "/cases/#{resource_id}/eligibility/check-result", headers: { "Cookie" => "service.sid=user-a" }

    expect(response).to be_redirect
    expect(CfeService).to have_received(:call).with(answers.merge("api_response" => {}), anything)
    expect(store.read.to_json).not_to include("provider.one@example.test")
    expect(store.read_header_username).to eq("provider.one@example.test")
  end

  context "with a host layout that renders account metadata" do
    before do
      I18n.backend.store_translations(:en, layouts: { rcw: { service: { homepage_url: "/" } } })
      allow(ModeConfig).to receive(:embedded_layout).and_return("rcw/application")
    end

    after { I18n.reload! }

    it "shows each current user's plain-text label after redirect and reload" do
      %w[user-a user-b].each do |session_id|
        username = session_id == "user-a" ? "provider.one@example.test" : "provider.two@example.test"
        other_username = session_id == "user-a" ? "provider.two@example.test" : "provider.one@example.test"
        question_path = open_question(session_id)
        store = JourneyDataStore::RedisStore.new(resource_id, session_id)
        store.write(store.read.merge("client_email" => "client.one@example.test"))

        get question_path, headers: { "Cookie" => "service.sid=#{session_id}" }

        header = Nokogiri::HTML(response.body).at_css(".moj-header")
        expect(header.at_css(".embedded-header__username")&.text).to eq(username)
        expect(header.css(".embedded-header__username a")).to be_empty
        expect(header.text).not_to include(other_username, "client.one@example.test")
        expect(header.css("a").map(&:text)).to include("Sign out")
        expect(store.read.to_json).not_to include(username)
      end

      expect(host_service_client).to have_received(:load).twice
    end

    it "renders non-email and HTML-looking labels as escaped plain text" do
      ["provider-account", "<strong>provider.one</strong>"].each do |username|
        allow(host_service_client).to receive(:load).and_return(
          double(status: 200, body: { "user" => { "username" => username } }.to_json),
        )

        open_question("user-a")

        item = Nokogiri::HTML(response.body).at_css(".embedded-header__username")
        expect(item.text).to eq(username)
        expect(item.element_children).to be_empty
      end
    end

    it "removes stale labels when the successful host response has a blank or invalid username" do
      [nil, "", " \t ", 42].each do |username|
        store = JourneyDataStore::RedisStore.new(resource_id, "user-a")
        store.write_header_username("provider.one@example.test")
        allow(host_service_client).to receive(:load).and_return(
          double(status: 200, body: { "user" => { "username" => username } }.to_json),
        )

        open_question("user-a")

        expect(Nokogiri::HTML(response.body).css(".embedded-header__username")).to be_empty
        expect(store.read_header_username).to be_nil
      end
    end

    it "uses updated host metadata when resuming a saved assessment" do
      question_path = open_question("user-a")
      answers = JourneyDataStore::RedisStore.new(resource_id, "user-a").read
      allow(host_service_client).to receive(:load).and_return(
        double(status: 200, body: {
          "data" => answers,
          "result" => { "indication" => true },
          "user" => { "username" => "provider.two@example.test" },
        }.to_json),
      )

      get "/cases/#{resource_id}/eligibility?destination=check-answers", headers: { "Cookie" => "service.sid=user-a" }
      expect(response).to redirect_to("/cases/#{resource_id}/eligibility/check-answers")
      get question_path, headers: { "Cookie" => "service.sid=user-a" }

      expect(Nokogiri::HTML(response.body).at_css(".embedded-header__username").text).to eq("provider.two@example.test")
      expect(response.body).not_to include("provider.one@example.test")
    end

    it "suppresses cached identity on authorisation and service error pages" do
      store = JourneyDataStore::RedisStore.new(resource_id, "user-a")
      store.write_header_username("provider.one@example.test")
      [403, 503].each do |status|
        allow(host_service_client).to receive(:load).and_return(double(status:, body: nil))

        get "/cases/#{resource_id}/eligibility", headers: { "Cookie" => "service.sid=user-a" }

        expect(response).to have_http_status(status)
        expect(response.body).not_to include("provider.one@example.test")
        expect(Nokogiri::HTML(response.body).css(".embedded-header__username")).to be_empty
      end
    end

    it "retains answers and separate metadata after a failed save without showing identity on the error page" do
      store = JourneyDataStore::RedisStore.new(resource_id, "user-a")
      store.write({ "client_age" => ClientAgeForm::STANDARD })
      store.write_header_username("provider.one@example.test")
      allow(host_service_client).to receive(:save).and_return(double(status: 503))

      post "/cases/#{resource_id}/eligibility/complete", headers: { "Cookie" => "service.sid=user-a" }

      expect(response).to have_http_status(:service_unavailable)
      expect(response.body).not_to include("provider.one@example.test")
      expect(store.read).to eq({ "client_age" => ClientAgeForm::STANDARD })
      expect(store.read_header_username).to eq("provider.one@example.test")
    end
  end

  def open_question(session_id)
    headers = { "Cookie" => "service.sid=#{session_id}" }
    get "/cases/#{resource_id}/eligibility", headers: headers
    expect(response).to be_redirect
    question_path = nil
    5.times do
      question_path = response.location
      get question_path, headers: headers
      break unless response.redirect?
    end
    expect(response).to have_http_status(:ok)
    question_path
  end
end
