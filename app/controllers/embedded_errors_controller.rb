# Rendered by EmbeddedExceptionsApp for Rails' generic 404/422/500 responses,
# so that they use the configured embedded layout rather than the static public pages.
class EmbeddedErrorsController < EmbeddedBaseController
  # Rails routes failed PUT/POST requests here too
  skip_forgery_protection

  def not_found
    render "embedded_errors/not_found", status: :not_found
  end

  def unprocessable_content
    render "embedded_errors/unprocessable_content", status: :unprocessable_entity
  end

  def internal_server_error
    render "embedded_errors/internal_server_error", status: :internal_server_error
  end
end
