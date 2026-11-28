class IdentitiesController < ApplicationController
  before_action :require_user
  rate_limit to: 10, within: 10.minutes, only: :verify, by: -> { current_user.id }
  rescue_from ForgeProfile::Error, Identity::VerificationError do |error|
    redirect_to account_path, alert: error.message
  end

  def create
    Identity.begin_verification!(current_user, ForgeProfile.parse(params[:profile_url]))
    redirect_to account_path, notice: "Add your code to the public profile, then check it below."
  end

  def destroy
    current_user.identities.find(params[:id]).destroy!
    redirect_to account_path, notice: "Profile removed."
  end

  def verify
    current_user.identities.find(params[:id]).verify!
    redirect_to account_path, notice: "Profile verified. You can remove the code."
  end
end
