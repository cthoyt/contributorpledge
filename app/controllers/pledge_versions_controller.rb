class PledgeVersionsController < ApplicationController
  def current
    @version = PledgeVersion.newest_first.first!
    @current_version = @version
    respond_to do |format|
      format.html { render :show }
      format.json { render json: @version.public_data }
    end
  end

  def index
    @versions = PledgeVersion.newest_first
    respond_to do |format|
      format.html
      format.json { render json: @versions.map(&:public_data) }
    end
  end

  def show
    @version = PledgeVersion.find_by!(number: params[:id])
    respond_to do |format|
      format.html { @current_version = PledgeVersion.newest_first.first }
      format.json { render json: @version.public_data }
    end
  end
end
