require "rails_helper"

RSpec.describe "Embedded review and result page titles", :embedded_only, ccq_mode: :embedded, type: :request do
  let(:resource_id) { "test_resource_id" }
  let(:review_path) { "/cases/#{resource_id}/eligibility/check-answers" }
  let(:result_path) { "/cases/#{resource_id}/eligibility/check-result" }
  let(:api_response) { FactoryBot.build(:api_result, eligible: "eligible") }
  let(:early_result) { nil }
  let(:journey_data) do
    FactoryBot.build(:instant_controlled_session, :with_conditional_assets).merge(
      "feature_flags" => FeatureFlags.session_flags,
      "api_response" => api_response,
      "early_result" => early_result,
    ).compact
  end
  let(:journey_store) { instance_double(JourneyDataStore::RedisStore, read: journey_data, read_header_username: nil, write: nil) }
  let(:embedded_layout) { "application" }

  before do
    allow(JourneyDataStore::RedisStore).to receive(:new).and_return(journey_store)
    allow(ModeConfig).to receive(:embedded_layout).and_return(embedded_layout)
  end

  def document_title
    Nokogiri::HTML(response.body).at_css("title").text
  end

  def heading_text
    Nokogiri::HTML(response.body).at_css("h1").text.squish
  end

  describe "with the default embedded layout" do
    it "titles the eligibility review" do
      get review_path

      expect(document_title).to eq("Check your eligibility answers | Check if your client qualifies for legal aid | GOV.UK")
      expect(heading_text).to eq("Check your answers")
    end

    it "titles a final eligible result without disclosing the outcome" do
      get result_path

      expect(document_title).to eq("Eligibility result | Check if your client qualifies for legal aid | GOV.UK")
    end

    context "when the client is not eligible" do
      let(:api_response) { FactoryBot.build(:api_result, eligible: "ineligible") }

      it "titles the final result with the same title" do
        get result_path

        expect(document_title).to eq("Eligibility result | Check if your client qualifies for legal aid | GOV.UK")
      end
    end

    context "when the check ends early" do
      let(:early_result) { { "type" => "gross_income", "result" => "ineligible", "gross_income_excess" => 1 } }

      it "titles the early result with the same title" do
        get result_path

        expect(document_title).to eq("Eligibility result | Check if your client qualifies for legal aid | GOV.UK")
      end
    end
  end

  context "with a host layout that adds its own page title suffix" do
    let(:embedded_layout) { "rcw/application" }

    before do
      I18n.backend.store_translations(:en, layouts: { rcw: { service: { homepage_url: "/" } } })
    end

    it "appends the host suffix to the review title" do
      get review_path

      expect(document_title).to eq("Check your eligibility answers - Record controlled work - GOV.UK")
    end

    it "appends the host suffix to the result title" do
      get result_path

      expect(document_title).to eq("Eligibility result - Record controlled work - GOV.UK")
    end
  end
end
