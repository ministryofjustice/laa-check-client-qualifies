require "rails_helper"

RSpec.describe KnownStepConstraint do
  def request_for(fragment)
    instance_double(ActionDispatch::Request, path_parameters: { step_url_fragment: fragment })
  end

  it "matches the URL fragment of every known question" do
    Flow::Handler::STEPS.each_value do |step|
      expect(described_class.matches?(request_for(step[:url_fragment]))).to be true
    end
  end

  it "does not match an unknown fragment" do
    expect(described_class.matches?(request_for("about-client8484"))).to be false
  end

  it "does not match a missing fragment" do
    expect(described_class.matches?(request_for(nil))).to be false
  end
end
