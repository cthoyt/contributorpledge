class AccountsController < ApplicationController
  before_action :require_user

  def show
    @signature = current_user.active_signature
    @version = PledgeVersion.newest_first.first!
    @identities = current_user.identities.order(:host, :username)
  end

  def edit
  end

  def destroy
    current_user.destroy!
    reset_session
    redirect_to root_path, notice: "Your account has been deleted."
  end
end
