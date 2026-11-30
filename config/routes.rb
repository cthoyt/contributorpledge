Rails.application.routes.draw do
  root "pledge_versions#current"
  get "github-app", to: "github_app#show", as: :github_app
  post "webhooks/github", to: "github_webhooks#create", as: :github_webhook
  get "api", to: "api_documentation#show", as: :api_documentation
  resources :pledge_versions, path: "pledge/versions", only: %i[index show], id: PledgeVersion::VERSION_PATTERN
  resources :signatories, only: %i[index show]
  resource :lookup, only: :show, controller: "lookups"
  get "sign-in", to: "sessions#new", as: :sign_in
  get "auth/:provider/callback", to: "sessions#oauth", provider: /github|orcid/
  resource :session, only: :destroy
  resources :magic_links, only: :create do
    collection do
      get :confirm
      post :redeem
    end
  end
  resource :account, only: %i[show edit destroy]
  resources :identities, only: %i[create destroy] do
    post :verify, on: :member
  end
  resource :signature, only: %i[create destroy]

  scope "/api/v1", as: :api, defaults: { format: :json }, constraints: { format: :json } do
    get "pledge", to: "pledge_versions#current"
    resources :pledge_versions, path: "pledge/versions", only: %i[index show], id: PledgeVersion::VERSION_PATTERN
    resources :signatories, only: %i[index show]
    resource :lookup, only: :show, controller: "lookups"
  end
  get "up", to: "rails/health#show"
end
