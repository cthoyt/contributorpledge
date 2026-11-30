class SessionsController < ApplicationController
  def new
  end

  def oauth
    auth = request.env.fetch("omniauth.auth")
    link_profile = request.env.fetch("omniauth.params")["link_profile"] == "1"
    sign_in_user(AuthenticationMethod.oauth!(auth, current_user, link_profile: link_profile))
  rescue AuthenticationMethod::IdentityConflict, Identity::VerificationError, ActiveRecord::RecordNotUnique
    provider = AuthenticationMethod::OAUTH_PROVIDERS.fetch(params[:provider])
    redirect_to sign_in_path, alert: "This #{provider} profile is linked to an existing account. Sign in with the original method."
  end

  def destroy
    reset_session
    redirect_to root_path, notice: "Signed out."
  end
end
