require "rails_helper"

RSpec.describe "Embedded generic error pages", :embedded_only, ccq_mode: :embedded, type: :request do
  let(:resource_id) { "test_resource_id" }
  let(:store) { instance_double(JourneyDataStore::RedisStore) }
  let(:client) { instance_double(HostServiceClient) }
  let(:session_data) { { "level_of_help" => "controlled", "immigration_or_asylum" => false, "client_age" => ClientAgeForm::STANDARD } }
  let(:embedded_layout) { "rcw/application" }
  let(:exception_env) do
    {
      "action_dispatch.show_exceptions" => :all,
      "action_dispatch.show_detailed_exceptions" => false,
      "action_dispatch.log_rescued_responses" => false,
    }
  end
  let(:document) { Nokogiri::HTML(response.body) }

  before do
    I18n.backend.store_translations(:en, layouts: { rcw: { service: { homepage_url: "/" } } })
    allow(ModeConfig).to receive(:embedded_layout).and_return(embedded_layout)
    allow(JourneyDataStore::RedisStore).to receive(:new).and_return(store)
    allow(store).to receive_messages(read: session_data, read_header_username: nil, write: true)
    allow(HostServiceClient).to receive(:new).and_return(client)
    allow(Rails.application).to receive(:env_config).and_return(Rails.application.env_config.merge(exception_env))
  end

  def get_with_exceptions(path)
    get path, env: exception_env
  end

  context "with the RCW layout" do
    it "renders the RCW-branded not found page for an unknown route" do
      get_with_exceptions "/cases/#{resource_id}/eligibility/check-answers/unknown/path"

      expect(response).to have_http_status(:not_found)
      expect(document.at_css("h1").text).to eq("Page not found")
      expect(document.at_css("title").text).to eq("Page not found - Record controlled work - GOV.UK")
    end

    it "renders the RCW-branded not found page for an unknown question" do
      get_with_exceptions "/cases/#{resource_id}/eligibility/about-client8484"

      expect(response).to have_http_status(:not_found)
      expect(document.at_css("h1").text).to eq("Page not found")
      expect(document.at_css("title").text).to eq("Page not found - Record controlled work - GOV.UK")
    end

    it "renders the not found page for an unknown question when changing answers" do
      get_with_exceptions "/cases/#{resource_id}/eligibility/about-client8484/check"

      expect(response).to have_http_status(:not_found)
      expect(document.at_css("h1").text).to eq("Page not found")
    end

    it "renders the not found page for a PUT to an unknown question" do
      put "/cases/#{resource_id}/eligibility/about-client8484", env: exception_env

      expect(response).to have_http_status(:not_found)
      expect(document.at_css("h1").text).to eq("Page not found")
    end

    it "renders the not found page for an unknown question without touching the journey store" do
      get_with_exceptions "/cases/#{resource_id}/eligibility/about-client8484"

      expect(store).not_to have_received(:read)
    end

    it "still routes a known question" do
      get "/cases/#{resource_id}/eligibility/client-age-group"

      expect(response).not_to have_http_status(:not_found)
    end

    it "renders the RCW-branded service problem page for an unexpected error" do
      allow(client).to receive(:load).and_raise(RuntimeError, "Synthetic failure")

      get_with_exceptions "/cases/#{resource_id}/eligibility"

      expect(response).to have_http_status(:internal_server_error)
      expect(document.at_css("h1").text).to eq("Sorry, there is a problem with the service")
      expect(document.at_css("title").text).to eq("Sorry, there is a problem with the service - Record controlled work - GOV.UK")
      expect(response.body).to include(
        '<a href="https://www.gov.uk/government/collections/controlled-work-application-forms" class="govuk-link">controlled work PDF forms</a>',
        '<a href="mailto:record-controlled-work@justice.gov.uk" class="govuk-link">Contact us</a> if you need help.',
        "Finish and return to case list",
      )
      expect(document.at_css("a.govuk-button")["href"]).to eq("/cases")
    end

    it "renders the RCW-branded service problem page for a 422" do
      allow(client).to receive(:load).and_raise(ActionController::InvalidAuthenticityToken)

      get_with_exceptions "/cases/#{resource_id}/eligibility"

      expect(response).to have_http_status(:unprocessable_content)
      expect(document.at_css("h1").text).to eq("Sorry, there is a problem with the service")
      expect(response.body).not_to include("controlled work PDF forms")
    end

    it "uses the host shell rather than the static CCQ page" do
      get_with_exceptions "/cases/#{resource_id}/eligibility/about-client8484"

      expect(document.at_css(".moj-header")).to be_present
      expect(document.at_css("footer .govuk-footer__inline-list")).to be_present
      expect(document.at_css(".govuk-service-navigation__service-name").text).to include("Record controlled work")
      expect(response.body).not_to include("Check if your client qualifies for legal aid")
    end

    context "with forgery protection enabled" do
      around do |example|
        original = ActionController::Base.allow_forgery_protection
        ActionController::Base.allow_forgery_protection = true
        example.run
      ensure
        ActionController::Base.allow_forgery_protection = original
      end

      it "renders the page for a PUT with an invalid token" do
        put "/cases/#{resource_id}/eligibility/client-age-group", params: { authenticity_token: "invalid" }, env: exception_env

        expect(response).to have_http_status(:unprocessable_content)
        expect(document.at_css("h1").text).to eq("Sorry, there is a problem with the service")
        expect(document.at_css(".moj-header")).to be_present
      end

      it "renders the 422 page for a POST with an invalid token" do
        post "/cases/#{resource_id}/eligibility/check-result", params: { authenticity_token: "invalid" }, env: exception_env

        expect(response).to have_http_status(:unprocessable_content)
        expect(document.at_css(".moj-header")).to be_present
      end
    end

    it "does not expose the exception details" do
      allow(client).to receive(:load).and_raise(RuntimeError, "SYNTHETIC-PRIVATE-DETAIL")

      get_with_exceptions "/cases/#{resource_id}/eligibility"

      expect(response).to have_http_status(:internal_server_error)
      expect(response.body).not_to include("SYNTHETIC-PRIVATE-DETAIL")
    end
  end

  context "with the default embedded layout" do
    let(:embedded_layout) { "application" }

    it "renders the page inside the default layout" do
      get_with_exceptions "/cases/#{resource_id}/eligibility/check-answers/unknown/path"

      expect(response).to have_http_status(:not_found)
      expect(document.at_css("title").text).to eq("Page not found | Check if your client qualifies for legal aid | GOV.UK")
    end
  end

  context "when the dynamic page cannot be rendered" do
    before do
      allow_any_instance_of(EmbeddedErrorsController).to receive(:render).and_raise(StandardError) # rubocop:disable RSpec/AnyInstance
    end

    it "serves the static page with the original status" do
      get_with_exceptions "/cases/#{resource_id}/eligibility/check-answers/unknown/path"

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("Page not found", "Check if your client qualifies for legal aid")
    end
  end
end
