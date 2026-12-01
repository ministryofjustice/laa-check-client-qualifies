# TODO: figure out if we can split this file to make
# it easier to maintain.
# Need to be careful with priority ordering.

Rails.application.routes.draw do
  if ModeConfig.admin_enabled?
    mount RailsAdmin::Engine => "/admin", as: "rails_admin"
  end

  if ModeConfig.oauth_enabled?
    devise_for :admins,
               controllers: { omniauth_callbacks: "admins/omniauth_callbacks" }

    get "/auth/subdomain_redirect", to: "oauth_redirects#subdomain_redirect", as: :subdomain_redirect
    post "/auth/google/redirect", to: "oauth_redirects#google_redirect", as: :google_oauth_redirect

    # Compatibility redirects from `/auth/*` → `/admins/auth/*`, preserving query params
    match "/auth/:provider/callback",
          to: redirect(status: 302) { |params, req|
            qs = req.query_string
            "/admins/auth/#{params[:provider]}/callback#{qs.present? ? "?#{qs}" : ''}"
          },
          via: %i[get post]

    match "/auth/:provider",
          to: redirect(status: 302) { |params, req|
            qs = req.query_string
            "/admins/auth/#{params[:provider]}#{qs.present? ? "?#{qs}" : ''}"
          },
          via: %i[get post]
  end

  resources :status, only: [:index]
  get "/health", to: "status#health"
  get "robots.txt", to: "robots#index"
  resource :cookies, only: %i[show update]
  resource :help, only: :show
  resource :privacy, as: :privacy, only: :show
  resource :accessibility, only: :show
  resources :updates, only: :index
  resources :documents, only: :show
  resources :feedbacks, only: %i[create update]

  if ModeConfig.embedded?
    root to: "status#index"

    # Targets of EmbeddedExceptionsApp
    get "/404", to: "embedded_errors#not_found"
    get "/422", to: "embedded_errors#unprocessable_content"
    get "/500", to: "embedded_errors#internal_server_error"
  end

  if ModeConfig.standalone?
    root to: "start#index"
    resources :start, only: [:index]
    resources :feature_flags, only: %i[index], path: "feature-flags"
    resources :basic_authentication_sessions, only: %i[new create]
    get "/no-analytics", to: "cookies#no_analytics_mode"
    get "instant-:session_type", to: "instant_sessions#create", as: :instant_session

    # Catch and redirect old-format URLs
    get "estimates/:assessment_code/build_estimates/:step", to: "redirects#build_estimate"
    get "estimates/:assessment_code/check_answers/:step", to: "redirects#check"
    put "estimates/:assessment_code/build_estimates/:step", to: "redirects#build_estimate"
    put "estimates/:assessment_code/check_answers/:step", to: "redirects#check"
    get "estimates/:assessment_code/check_answers", to: "redirects#check_answers"
    get "estimates/:assessment_code", to: "redirects#result"
    get "estimates/:assessment_code/print", to: "redirects#result"
    get "estimates/:assessment_code/download", to: "redirects#result"
    get "estimates/:assessment_code/check_answers", to: "redirects#check_answers"
    get "estimates/:assessment_code/controlled_work_document_selections/new", to: "redirects#cw_forms"
    post "estimates/:assessment_code/controlled_work_document_selections", to: "redirects#cw_forms"
    get "download-cw-form/:assessment_code", to: "redirects#cw_forms"
    post "download-cw-form/:assessment_code", to: "redirects#cw_forms"
    get "which-controlled-work-form/:assessment_code", to: "redirects#cw_forms"
    post "which-controlled-work-form/:assessment_code", to: "redirects#cw_forms"
    get "provider_users", to: redirect("/new-check")
    get "do-you-give-legal-advice-or-provide-legal-services", to: redirect("/new-check")
    get "/print/:assessment_code", to: "results#download"

    get "new-check", to: "checks#new", as: :new_check
    get "check-answers/:assessment_code", to: "checks#check_answers", as: :check_answers
    get "service-end/:assessment_code", to: "checks#end_of_journey", as: :end_of_journey
    get "cannot-use-service/:assessment_code/:step", to: "cannot_use_service#show", as: :cannot_use_service

    get "/download/:assessment_code", to: "results#download", as: :download_result
    get "/cw-form/:assessment_code", to: "controlled_work_document_selections#download", as: :download_cw_form

    get "select-cw-form/:assessment_code", to: "controlled_work_document_selections#new", as: :controlled_work_document_selection
    post "select-cw-form/:assessment_code", to: "controlled_work_document_selections#create"

    get "check-result/:assessment_code", to: "results#show", as: :result
    post "check-result/:assessment_code", to: "results#create"
    post "check-result/:assessment_code/:step", to: "results#early_result_redirect", as: :early_result_redirect

    constraints KnownStepConstraint do
      get ":step_url_fragment/:assessment_code", to: "forms#show", as: :step
      put ":step_url_fragment/:assessment_code", to: "forms#update"
      get ":step_url_fragment/:assessment_code/check", to: "change_answers#show", as: :check_step
      put ":step_url_fragment/:assessment_code/check", to: "change_answers#update"
    end
  end

  if ModeConfig.authenticated_flow_enabled?
    # Landing route — entry point from the host service
    scope "/cases/:resource_id/eligibility" do
      get "/", to: "embedded_landings#show", as: :landing
      get "check-answers", to: "embedded_checks#check_answers", as: :check_answers
      get "check-result", to: "embedded_results#show", as: :result
      post "check-result", to: "embedded_results#create"
      post "check-result/:step", to: "embedded_results#early_result_redirect", as: :early_result_redirect
      post "complete", to: "embedded_results#complete", as: :embedded_complete
      get "cannot-use-service/:step", to: "embedded_cannot_use_service#show", as: :cannot_use_service
      # Unknown question fragments don't match, so they 404 rather than raising in the controller
      known_step = ->(request) { Flow::Handler.step_from_url_fragment(request.path_parameters[:step_url_fragment]).present? }
      constraints(known_step) do
        constraints KnownStepConstraint do
          get ":step_url_fragment", to: "embedded_forms#show", as: :step
          put ":step_url_fragment", to: "embedded_forms#update"
          get ":step_url_fragment/check", to: "embedded_change_answers#show", as: :check_step
          put ":step_url_fragment/check", to: "embedded_change_answers#update"
        end
      end
    end
  end
end
