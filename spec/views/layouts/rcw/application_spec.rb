require "rails_helper"

RSpec.describe "layouts/rcw/application", :embedded_only, ccq_mode: :embedded, type: :view do
  before do
    view.extend(EmbeddedBaseController._helpers)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("HOST_SERVICE_GTM_CONTAINER_ID").and_return("GTM-TEST")
    allow(ENV).to receive(:[]).with("HOST_SERVICE_GA4_MEASUREMENT_ID").and_return("G-TEST")
    allow(ENV).to receive(:[]).with("HOST_SERVICE_ANALYTICS_ENVIRONMENT").and_return("staging")
    allow(view).to receive_messages(content_security_policy_nonce: "ccq-nonce", embedded_header_username: nil)
    allow(view).to receive(:t).and_call_original
    allow(view).to receive(:t).with("layouts.rcw.service.homepage_url").and_return("/")
  end

  it "includes the host analytics script with CCQ's nonce and shared consent" do
    cookies[CookiesController::COOKIE_CHOICE_NAME] = "accepted"

    render inline: "<h1>Assessment</h1>", layout: "layouts/rcw/application"

    script = Nokogiri::HTML(rendered).at_css('script[src="/js/analytics.js"]')
    expect(script).not_to be_nil
    expect(script.attributes.transform_values(&:value)).to include(
      "nonce" => "ccq-nonce",
      "defer" => "defer",
      "data-container-id" => "GTM-TEST",
      "data-measurement-id" => "G-TEST",
      "data-environment" => "staging",
      "data-consent" => "accepted",
    )
  end

  { nil => "none", "rejected" => "rejected", "unexpected" => "none" }.each do |choice, expected_consent|
    it "includes the shared script with consent #{expected_consent.inspect} for #{choice.inspect}" do
      cookies[CookiesController::COOKIE_CHOICE_NAME] = choice

      render inline: "<h1>Assessment</h1>", layout: "layouts/rcw/application"

      expect(Nokogiri::HTML(rendered).at_css('script[src="/js/analytics.js"]')["data-consent"]).to eq(expected_consent)
    end
  end

  %w[uat production].each do |environment|
    it "includes the shared script in #{environment}" do
      allow(ENV).to receive(:[]).with("HOST_SERVICE_ANALYTICS_ENVIRONMENT").and_return(environment)

      render inline: "<h1>Assessment</h1>", layout: "layouts/rcw/application"

      expect(Nokogiri::HTML(rendered).at_css('script[src="/js/analytics.js"]')["data-environment"]).to eq(environment)
    end
  end

  %w[HOST_SERVICE_GTM_CONTAINER_ID HOST_SERVICE_GA4_MEASUREMENT_ID HOST_SERVICE_ANALYTICS_ENVIRONMENT].each do |setting|
    [nil, "", "   "].each do |value|
      it "omits the shared script when #{setting} is #{value.inspect}" do
        allow(ENV).to receive(:[]).with(setting).and_return(value)

        render inline: "<h1>Assessment</h1>", layout: "layouts/rcw/application"

        expect(Nokogiri::HTML(rendered).at_css('script[src="/js/analytics.js"]')).to be_nil
      end
    end
  end

  it "omits the shared script for an unsupported analytics environment" do
    allow(ENV).to receive(:[]).with("HOST_SERVICE_ANALYTICS_ENVIRONMENT").and_return("development")

    render inline: "<h1>Assessment</h1>", layout: "layouts/rcw/application"

    expect(Nokogiri::HTML(rendered).at_css('script[src="/js/analytics.js"]')).to be_nil
  end

  it "never includes the standalone banner, container or noscript iframe" do
    cookies[CookiesController::COOKIE_CHOICE_NAME] = "accepted"
    allow(ENV).to receive(:[]).with("GOOGLE_TAG_MANAGER_ID").and_return("GTM-STANDALONE")

    render inline: "<h1>Assessment</h1>", layout: "layouts/rcw/application"

    document = Nokogiri::HTML(rendered)
    expect(document.at_css(".govuk-cookie-banner")).to be_nil
    expect(document.at_css('iframe, script[src*="googletagmanager.com"]')).to be_nil
    expect(rendered).not_to include("GTM-STANDALONE")
  end

  it "links the footer to the host policy pages even without analytics configuration" do
    allow(ENV).to receive(:[]).with("HOST_SERVICE_GTM_CONTAINER_ID").and_return(nil)

    render inline: "<h1>Assessment</h1>", layout: "layouts/rcw/application"

    links = Nokogiri::HTML(rendered).css("footer .govuk-footer__inline-list a")
    expect(links.map { |link| [link.text, link["href"]] }).to eq([
      ["Cookies", "/cookies"],
      ["Accessibility statement", "/accessibility"],
      ["Privacy policy", "/privacy-policy"],
    ])
  end

  describe "document title" do
    def rendered_title
      Nokogiri::HTML(rendered).at_css("title").text
    end

    it "uses the embedded format with the page name first" do
      render inline: "<% content_for :page_title, 'Client age' %><h1>Client age</h1>", layout: "layouts/rcw/application"

      expect(rendered_title).to eq("Client age - Record controlled work - GOV.UK")
    end

    it "uses the service name alone when the page has no title" do
      render inline: "<h1>Assessment</h1>", layout: "layouts/rcw/application"

      expect(rendered_title).to eq("Record controlled work - GOV.UK")
    end

    it "prefixes the title with Error when the form has validation errors" do
      form = ClientAgeForm.new(client_age: "invalid")
      form.valid?
      assign(:form, form)

      render inline: "<% content_for :page_title, 'Client age' %><h1>Client age</h1>", layout: "layouts/rcw/application"

      expect(rendered_title).to eq("Error: Client age - Record controlled work - GOV.UK")
    end

    it "does not prefix the title when the form has no errors" do
      form = ClientAgeForm.new(client_age: ClientAgeForm::STANDARD)
      form.valid?
      assign(:form, form)

      render inline: "<% content_for :page_title, 'Client age' %><h1>Client age</h1>", layout: "layouts/rcw/application"

      expect(rendered_title).to eq("Client age - Record controlled work - GOV.UK")
    end
  end
end
