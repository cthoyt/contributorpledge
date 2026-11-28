class MagicLinksController < ApplicationController
  rate_limit to: 8, within: 10.minutes, only: :create

  def create
    method, token = AuthenticationMethod.issue_email_link!(params[:email])
    SignInMailer.magic_link(method.identifier, token).deliver_now if token
    redirect_to sign_in_path, notice: "Check your inbox for your most recent sign-in link. Each link is valid for 15 minutes."
  rescue ArgumentError => error
    redirect_to sign_in_path, alert: error.message
  rescue Net::SMTPError, Timeout::Error, SocketError, IOError, SystemCallError, OpenSSL::SSL::SSLError => error
    method.cancel_delivery!(token) if token
    Rails.logger.warn("Magic link delivery failed (#{error.class})")
    redirect_to sign_in_path, alert: "Email delivery failed. Please request a new link."
  end

  def confirm
    @token = params[:token]
    response.headers["Cache-Control"] = "no-store"
  end

  def redeem
    user = AuthenticationMethod.redeem(params[:token])
    if user
      sign_in_user(user)
    else
      redirect_to sign_in_path, alert: "This link has expired or has already been used."
    end
  end
end
