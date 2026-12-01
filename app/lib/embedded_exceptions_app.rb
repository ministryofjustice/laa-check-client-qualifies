# Exceptions app for embedded mode. Renders the error pages through the configured
# embedded layout, falling back to Rails' static public pages if that is not possible
# (no matching route, or the dynamic page itself fails to render).
class EmbeddedExceptionsApp
  def initialize(routes, fallback: ActionDispatch::PublicExceptions.new(Rails.public_path))
    @routes = routes
    @fallback = fallback
  end

  def call(env)
    # Failed PUT/POST requests arrive with their original method. Rendering an error page is
    # read-only, so route it as a GET, which also keeps forgery verification out of the error path.
    response = @routes.call(env.merge("REQUEST_METHOD" => "GET"))
    return @fallback.call(env) if response[1]["X-Cascade"] == "pass"

    response
  rescue StandardError => e
    Rails.logger.error("EmbeddedExceptionsApp could not render the error page: #{e.class}: #{e.message}")
    @fallback.call(env)
  end
end
