require "rails_helper"

RSpec.describe EmbeddedResultsController, ccq_mode: :embedded, type: :controller do
  let(:session_id) { "test_session_id" }

  describe "GET #show", :embedded_only do
    let(:resource_id) { "test_resource_id" }
    let(:session_data) { { "key" => "value", "api_response" => {} } }
    let(:journey_store) { instance_double(JourneyDataStore::RedisStore) }

    before do
      allow(JourneyDataStore::RedisStore).to receive(:new).with(resource_id, anything).and_return(journey_store)
      allow(journey_store).to receive(:read).and_return(session_data)
      allow(journey_store).to receive(:write)
      get :show, params: { resource_id: }
    end

    it "loads the session data from the journey store" do
      expect(journey_store).to have_received(:read)
    end

    it "renders the results show template" do
      expect(response).to render_template("results/show")
    end

    it "assigns the model with the session data" do
      expect(assigns(:model)).to be_a(CalculationResult)
      expect(assigns(:model).level_of_help).to eq("certificated")
    end

    it "assigns a back-to-case path for embedded navigation" do
      expect(assigns(:embedded_case_path)).to eq("/cases/#{resource_id}/task-list")
    end

    it "renders without standalone route helpers" do
      allow(controller).to receive(:respond_to?).and_call_original
      allow(controller).to receive(:respond_to?).with(:download_result_path, any_args).and_return(false)
      allow(controller).to receive(:respond_to?).with(:new_check_path, any_args).and_return(false)

      expect { get :show, params: { resource_id: } }.not_to raise_error
      expect(response).to render_template("results/show")
    end
  end

  describe "POST #create", :embedded_only do
    let(:resource_id) { "test_resource_id" }
    let(:session_data) { { "key" => "value", "feature_flags" => {}, "pending" => true, "early_result" => { "result" => "ineligible" } } }
    let(:journey_store) { instance_double(JourneyDataStore::RedisStore) }
    let(:api_response) { { "result" => "some_result" } }
    let(:submit_result) { post :create, params: { resource_id: } }

    before do
      allow(JourneyDataStore::RedisStore).to receive(:new).with(resource_id, anything).and_return(journey_store)
      allow(journey_store).to receive(:read).and_return(session_data)
      allow(journey_store).to receive(:write)
      allow(CfeService).to receive(:call).and_return(api_response)
      allow(HostServiceClient).to receive(:new).and_return(instance_double(HostServiceClient, save: double(status: 200)))
    end

    it "calls the CfeService with the session data and relevant steps" do
      submit_result
      expect(CfeService).to have_received(:call).with(session_data, Steps::Helper.relevant_steps(session_data))
    end

    it "stores the API response in the session data" do
      submit_result
      expect(journey_store).to have_received(:write).with(hash_including("api_response" => api_response))
    end
  end

  describe "POST #early_result_redirect", :embedded_only do
    let(:resource_id) { "test_resource_id" }
    let(:session_data) { { "key" => "value", "feature_flags" => {}, "pending" => true, "early_result" => { "result" => "ineligible" } } }
    let(:journey_store) { instance_double(JourneyDataStore::RedisStore) }
    let(:api_response) { { "result" => "some_result" } }
    let(:previous_step) { :some_step }
    let(:submit_result) { post :early_result_redirect, params: { resource_id:, step: previous_step } }

    before do
      allow(JourneyDataStore::RedisStore).to receive(:new).with(resource_id, anything).and_return(journey_store)
      allow(journey_store).to receive(:read).and_return(session_data)
      allow(journey_store).to receive(:write)
      allow(CfeService).to receive(:call).and_return(api_response)
      allow(HostServiceClient).to receive(:new).and_return(instance_double(HostServiceClient, save: double(status: 200)))
    end

    it "calls the CfeService with the session data and completed steps for the previous step" do
      submit_result
      expect(CfeService).to have_received(:call).with(session_data, Steps::Helper.completed_steps_for(session_data, previous_step))
    end

    it "stores the API response in the session data" do
      submit_result
      expect(journey_store).to have_received(:write).with(hash_including("api_response" => api_response))
    end
  end

  shared_examples "a saved embedded result submission" do
    let(:host_service_client) { instance_double(HostServiceClient) }
    let(:host_service_response) { double(status: 200) }
    let(:logger) { object_double(Rails.logger, info: nil, warn: nil, error: nil) }

    before do
      allow(Rails).to receive(:logger).and_return(logger)
      allow(logger).to receive(:tagged).and_yield
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with("HOST_SERVICE_SESSION_COOKIES", "").and_return("service.sid")
      allow(controller).to receive(:cookies).and_return(
        { "service.sid" => session_id },
      )
      allow(JourneyDataStore::RedisStore).to receive(:new).with(resource_id, session_id).and_return(journey_store)
      allow(journey_store).to receive(:read).and_return(session_data)
      allow(journey_store).to receive(:write)
      allow(journey_store).to receive(:delete)
      allow(CfeService).to receive(:call).and_return(api_response)
      allow(HostServiceClient).to receive(:new).and_return(host_service_client)
      allow(host_service_client).to receive(:save).and_return(host_service_response)
    end

    it "saves the CFE response and filtered answers once before showing results" do
      allow(host_service_client).to receive(:save) do
        expect(session_data["api_response"]).to eq(api_response)
        host_service_response
      end
      submit_result

      expect(host_service_client).to have_received(:save).once.with(
        application_id: resource_id,
        eligibility_assessment: { "key" => "value", "api_response" => api_response },
        cookies: anything,
      )
      expect(response).to redirect_to(result_path(resource_id:))
      expect(journey_store).not_to have_received(:delete)
    end

    it "does not log completion on submission, leaving that to the return to the host" do
      submit_result

      expect(logger).not_to have_received(:info)
    end

    it "does not log completion if saving fails" do
      allow(host_service_client).to receive(:save).and_return(double(status: 500))
      submit_result
      expect(logger).not_to have_received(:info).with(hash_including(context: hash_including(event: "embedded.journey.completed")))
      expect(journey_store).to have_received(:write).with(hash_including("api_response" => api_response))
      expect(response).not_to redirect_to(result_path(resource_id:))
    end

    it "can resubmit after an upstream failure without deleting the journey" do
      allow(host_service_client).to receive(:save).and_return(double(status: 500), host_service_response)

      submit_result
      expect(response).to have_http_status(:service_unavailable)

      submit_result
      expect(response).to redirect_to(result_path(resource_id:))
      expect(CfeService).to have_received(:call).twice
      expect(host_service_client).to have_received(:save).twice
      expect(journey_store).not_to have_received(:delete)
    end

    it "does not attempt a host save when CFE fails" do
      allow(CfeService).to receive(:call).and_raise("CFE unavailable")

      expect { submit_result }.to raise_error(RuntimeError, "CFE unavailable")
      expect(host_service_client).not_to have_received(:save)
    end

    it "renders the session expired page if the host service returns 401" do
      allow(host_service_client).to receive(:save).and_return(double(status: 401))
      submit_result
      expect(journey_store).not_to have_received(:delete)
      expect(response).to have_http_status(:unauthorized)
      expect(response).to render_template("errors/session_expired")
      expect(logger).to have_received(:warn).once.with(hash_including(
                                                         context: hash_including(event: "security.authentication.failed", statusCode: 401),
                                                       ))
    end

    it "redirects to host reauthentication when the host service returns 302" do
      allow(host_service_client).to receive(:save).and_return(
        double(status: 302, headers: { "location" => "https://test.host/auth/sign-in?foo=bar" }),
      )
      request.env["HTTP_REFERER"] = "http://test.host/cases/#{resource_id}/eligibility/check-result"

      submit_result
      expect(journey_store).not_to have_received(:delete)

      redirect_uri = URI.parse(response.location)
      query_params = Rack::Utils.parse_nested_query(redirect_uri.query)

      expect(redirect_uri.to_s).to start_with("https://test.host/auth/sign-in")
      expect(query_params["foo"]).to eq("bar")
      expect(query_params["returnTo"]).to eq(landing_path(resource_id:, destination: "check-answers"))
    end

    it "returns to a GET landing route after reauthentication even when referer is missing" do
      allow(host_service_client).to receive(:save).and_return(
        double(status: 302, headers: { "location" => "https://test.host/auth/sign-in" }),
      )
      request.env.delete("HTTP_REFERER")

      submit_result
      expect(journey_store).not_to have_received(:delete)

      redirect_uri = URI.parse(response.location)
      query_params = Rack::Utils.parse_nested_query(redirect_uri.query)

      expect(query_params["returnTo"]).to eq(landing_path(resource_id:, destination: "check-answers"))
    end

    it "renders service unavailable when host reauthentication redirect location host is unexpected" do
      allow(host_service_client).to receive(:save).and_return(
        double(status: 302, headers: { "location" => "https://login.example.com/auth/sign-in" }),
      )

      submit_result

      expect(journey_store).not_to have_received(:delete)
      expect(response).to have_http_status(:service_unavailable)
      expect(response).to render_template("errors/service_unavailable")
    end

    it "renders service unavailable when host reauthentication redirect location is missing" do
      allow(host_service_client).to receive(:save).and_return(double(status: 302, headers: {}))

      submit_result

      expect(journey_store).not_to have_received(:delete)
      expect(response).to have_http_status(:service_unavailable)
      expect(response).to render_template("errors/service_unavailable")
    end

    it "renders the access denied page if the host service returns 403" do
      allow(host_service_client).to receive(:save).and_return(double(status: 403))
      submit_result
      expect(journey_store).not_to have_received(:delete)
      expect(response).to have_http_status(:forbidden)
      expect(response).to render_template("errors/access_denied")
      expect(logger).to have_received(:warn).once.with(hash_including(
                                                         context: hash_including(event: "security.authorisation.denied", statusCode: 403),
                                                       ))
    end

    it "renders the service unavailable page if the host service returns any other error" do
      allow(host_service_client).to receive(:save).and_return(double(status: 500))
      submit_result
      expect(journey_store).not_to have_received(:delete)
      expect(response).to have_http_status(:service_unavailable)
      expect(response).to render_template("errors/service_unavailable")
      expect(logger).to have_received(:error).once.with(hash_including(
                                                          context: hash_including(event: "embedded.host.request.failed", statusCode: 500),
                                                        ))
    end

    it "renders the service unavailable page if there is a connection error" do
      allow(host_service_client).to receive(:save).and_raise(HostServiceClient::ConnectionError)
      submit_result
      expect(journey_store).not_to have_received(:delete)
      expect(response).to have_http_status(:service_unavailable)
      expect(response).to render_template("errors/service_unavailable")
      expect(logger).to have_received(:error).once.with(hash_including(
                                                          context: hash_including(event: "embedded.host.request.failed", reason: "transport_error"),
                                                        ))
    end
  end

  %i[create early_result_redirect].each do |action|
    describe "POST ##{action} save outcomes", :embedded_only do
      let(:resource_id) { "test_resource_id" }
      let(:session_data) { { "key" => "value", "feature_flags" => {}, "pending" => true, "early_result" => { "result" => "ineligible" } } }
      let(:journey_store) { instance_double(JourneyDataStore::RedisStore) }
      let(:api_response) { { "result" => "some_result" } }

      define_method(:submit_result) do
        params = action == :early_result_redirect ? { resource_id:, step: :some_step } : { resource_id: }
        post action, params:
      end

      it_behaves_like "a saved embedded result submission"
    end
  end

  describe "POST #complete", :embedded_only do
    let(:resource_id) { "test_resource_id" }
    let(:journey_store) { instance_double(JourneyDataStore::RedisStore) }
    let(:logger) { object_double(Rails.logger, info: nil, warn: nil, error: nil) }

    before do
      allow(Rails).to receive(:logger).and_return(logger)
      allow(logger).to receive(:tagged).and_yield
      allow(JourneyDataStore::RedisStore).to receive(:new).and_return(journey_store)
      allow(journey_store).to receive(:write)
      allow(journey_store).to receive(:delete).and_return(true)
    end

    it "does not save to the host again" do
      expect(HostServiceClient).not_to receive(:new)

      post :complete, params: { resource_id: }
    end

    it "deletes the journey store" do
      post :complete, params: { resource_id: }

      expect(journey_store).to have_received(:delete)
      expect(journey_store).not_to have_received(:write)
    end

    it "redirects to the case page" do
      post :complete, params: { resource_id: }

      expect(response).to redirect_to("/cases/#{resource_id}/task-list")
    end

    it "logs completion after deleting the saved journey" do
      allow(journey_store).to receive(:delete) do
        expect(logger).not_to have_received(:info)
        true
      end

      post :complete, params: { resource_id: }

      expect(logger).to have_received(:info).once.with(hash_including(
                                                         message: "Embedded journey completed", context: hash_including(event: "embedded.journey.completed", caseId: resource_id),
                                                       ))
    end

    it "does not log completion when there was nothing to delete" do
      allow(journey_store).to receive(:delete).and_return(false)

      post :complete, params: { resource_id: }

      expect(response).to redirect_to("/cases/#{resource_id}/task-list")
      expect(logger).not_to have_received(:info)
    end

    it "does not log completion when cache deletion raises" do
      allow(journey_store).to receive(:delete).and_raise("Synthetic cache failure")

      expect { post :complete, params: { resource_id: } }.to raise_error(RuntimeError, "Synthetic cache failure")
      expect(logger).not_to have_received(:info)
    end

    it "still returns to the case when there is no host session to key the journey on" do
      allow(journey_store).to receive(:delete).and_raise(JourneyDataStore::KeyNotFound)

      post :complete, params: { resource_id: }

      expect(response).to redirect_to("/cases/#{resource_id}/task-list")
      expect(logger).not_to have_received(:info)
    end
  end

  describe "private helpers", :embedded_only do
    before do
      allow(EmbeddedBaseController).to receive(:local_prefixes).and_return(%w[embedded_base])
    end

    it "described local_prefixes are prepended to superclass prefixes" do
      expect(described_class.local_prefixes).to eq(%w[results embedded_base])
    end
  end
end
