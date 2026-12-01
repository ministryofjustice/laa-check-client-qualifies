require "rails_helper"

RSpec.describe "Unknown question URLs in standalone mode", type: :feature do
  let(:code) { "unknown-step-code" }

  before { set_session(code, { "level_of_help" => "controlled", "client_age" => ClientAgeForm::STANDARD }) }

  it "does not route an unknown question even with a valid session" do
    expect { visit "/about-client8484/#{code}" }.to raise_error(ActionController::RoutingError)
  end

  it "does not route an unknown question when changing answers" do
    expect { visit "/about-client8484/#{code}/check" }.to raise_error(ActionController::RoutingError)
  end

  it "still serves a known question" do
    visit "/client-age-group/#{code}"

    expect(page).to have_current_path("/client-age-group/#{code}")
  end
end
