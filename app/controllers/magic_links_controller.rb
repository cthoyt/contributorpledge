class MagicLinksController < ApplicationController
  rate_limit to: 8, within: 10.minutes, only: :create

  def create
    linking = current_user && params[:link] == "1"
    back = linking ? account_path : sign_in_path
    method, token = AuthenticationMethod.issue_email_link!(params[:email])
    # Only a link requested from this signed-in session may attach an email to the account.
    session[:link_token] = method.token_digest if linking && token
    SignInMailer.magic_link(method.identifier, token).deliver_now if token
    redirect_to back, notice: "Check your inbox for your most recent sign-in link. Each link is valid for 15 minutes."
  rescue ArgumentError => error
    redirect_to back, alert: error.message
  rescue Net::SMTPError, Timeout::Error, SocketError, IOError, SystemCallError, OpenSSL::SSL::SSLError => error
    method.cancel_delivery!(token) if token
    Rails.logger.warn("Magic link delivery failed (#{error.class})")
    redirect_to back, alert: "Email delivery failed. Please request a new link."
  end

  def confirm
    @token = params[:token]
    response.headers["Cache-Control"] = "no-store"
  end

  def redeem
    user = AuthenticationMethod.redeem(params[:token], link_to: current_user, link_token: session[:link_token])
    if user
      sign_in_user(user)
    else
      redirect_to sign_in_path, alert: "This link has expired or has already been used."
    end
  rescue AuthenticationMethod::IdentityConflict
    redirect_to sign_in_path, alert: "The account changed during linking. Sign in and request a new link."
  end
end
