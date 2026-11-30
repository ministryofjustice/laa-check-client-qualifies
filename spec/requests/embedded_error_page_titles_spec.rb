require "rails_helper"

RSpec.describe "Embedded error page titles", :embedded_only, ccq_mode: :embedded, type: :request do
  let(:resource_id) { "test_resource_id" }
  let(:landing_path) { "/cases/#{resource_id}/eligibility/" }
  let(:host_service_client) { instance_double(HostServiceClient) }
  let(:embedded_layout) { "application" }

  before do
    allow(ModeConfig).to receive(:embedded_layout).and_return(embedded_layout)
    allow(HostServiceClient).to receive(:new).and_return(host_service_client)
  end

  def document_title
    Nokogiri::HTML(response.body).at_css("title").text
  end

  context "with the default embedded layout" do
    it "titles the session expired page" do
      stub_host_status(401)
      get landing_path

      expect(document_title).to eq("Eligibility check session expired | Check if your client qualifies for legal aid | GOV.UK")
    end

    it "titles the access denied page" do
      stub_host_status(403)
      get landing_path

      expect(document_title).to eq("You cannot access this eligibility check | Check if your client qualifies for legal aid | GOV.UK")
    end

    it "titles the service unavailable page" do
      stub_host_status(500)
      get landing_path

      expect(document_title).to eq("Eligibility check unavailable | Check if your client qualifies for legal aid | GOV.UK")
    end
  end

  context "with the RCW host layout" do
    let(:embedded_layout) { "rcw/application" }

    before do
      I18n.backend.store_translations(:en, layouts: { rcw: { service: { homepage_url: "/" } } })
    end

    it "titles the session expired page in the RCW format without an error prefix" do
      stub_host_status(401)
      get landing_path

      expect(document_title).to eq("Eligibility check session expired - Record controlled work - GOV.UK")
    end

    it "titles the access denied page in the RCW format" do
      stub_host_status(403)
      get landing_path

      expect(document_title).to eq("You cannot access this eligibility check - Record controlled work - GOV.UK")
    end

    it "titles the service unavailable page in the RCW format" do
      stub_host_status(500)
      get landing_path

      expect(document_title).to eq("Eligibility check unavailable - Record controlled work - GOV.UK")
    end
  end

  def stub_host_status(status)
    allow(host_service_client).to receive(:load).and_return(double(status:, body: {}.to_json))
  end
end
