class LookupsController < ApplicationController
  def show
    return if params[:profile_url].nil? && request.format.html?
    @profile = ForgeProfile.parse(params[:profile_url])
    @identity = Identity.lookup(@profile)
    @signature = @identity&.user&.active_signature
    render_result
  rescue ForgeProfile::InvalidURL => error
    render_result(:unprocessable_entity, error.message)
  end

  def render_result(status = :ok, error = nil)
    @error = error
    respond_to do |format|
      format.html { render :show, status: status }
      format.json do
        payload = error ? { error: error } : { signed: @signature.present?, signature: @signature&.public_data }
        render json: payload, status: status
      end
    end
  end
end
