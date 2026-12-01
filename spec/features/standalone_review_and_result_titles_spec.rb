require "rails_helper"

RSpec.describe "Standalone review and result page titles" do
  before do
    visit root_path # Triggers the session cookie to be set

    allow(CfeConnection).to receive(:assess).and_return(api_response)
  end

  let(:api_response) { FactoryBot.build(:api_result, eligible: "eligible") }

  scenario "the review page keeps its standalone title" do
    visit "instant-certificated"

    expect(page.title).to eq("Check your answers | Check if your client qualifies for legal aid | GOV.UK")
  end

  scenario "a likely-to-qualify result keeps its standalone title" do
    visit "instant-certificated"
    click_on "Submit"

    expect(page.title).to eq(
      "Your client is likely to qualify for civil legal aid, for certificated work | Check if your client qualifies for legal aid | GOV.UK",
    )
  end

  context "when the client is not eligible" do
    let(:api_response) { FactoryBot.build(:api_result, eligible: "ineligible") }

    scenario "a not-likely-to-qualify result keeps its standalone title" do
      visit "instant-certificated"
      click_on "Submit"

      expect(page.title).to eq(
        "Your client is not likely to qualify for civil legal aid, for certificated work | Check if your client qualifies for legal aid | GOV.UK",
      )
    end
  end
end
