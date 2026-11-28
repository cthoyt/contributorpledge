class SignatoriesController < ApplicationController
  def index
    @page = params[:page].to_s.to_i.clamp(1, 10_000_000)
    rows = Signature.page(@page).preload(:pledge_version, user: :verified_identities).to_a
    @signatures = rows.first(50)
    @next_page = @page + 1 if rows.size > 50
    respond_to do |format|
      format.html
      format.json { render json: { signatories: @signatures.map(&:public_data), next_page: @next_page } }
    end
  end

  def show
    @signature = Signature.active.find_by(public_id: params[:id])
    unless @signature
      kept = Signature.replacement_for(params[:id]) || raise(ActiveRecord::RecordNotFound)
      return redirect_to(request.format.json? ? api_signatory_path(kept) : signatory_path(kept))
    end
    respond_to do |format|
      format.html
      format.json { render json: @signature.public_data }
    end
  end
end
