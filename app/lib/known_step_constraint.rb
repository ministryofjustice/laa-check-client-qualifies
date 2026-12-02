# Route constraint matching only URL fragments that belong to a known question,
# so unknown fragments fall through to a 404 rather than raising in a controller.
class KnownStepConstraint
  def self.matches?(request)
    Flow::Handler.step_from_url_fragment(request.path_parameters[:step_url_fragment]).present?
  end
end
