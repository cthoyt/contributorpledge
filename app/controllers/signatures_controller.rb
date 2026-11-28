class SignaturesController < ApplicationController
  before_action :require_user

  def create
    version = PledgeVersion.newest_first.first!
    if params[:pledge_version] != version.number
      redirect_to root_path, alert: "The pledge has changed. Read the current version before signing."
    else
      signature = current_user.sign!(version)
      redirect_to signatory_path(signature), notice: "You signed the pledge."
    end
  end

  def destroy
    current_user.withdraw!
    redirect_to account_path, notice: "Your signature has been withdrawn."
  end
end
