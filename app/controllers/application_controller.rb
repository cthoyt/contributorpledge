class ApplicationController < ActionController::Base
  helper_method :current_user
  def current_user
    @current_user ||= User.find_by(id: session[:user_id]) if session[:user_id]
  end

  def require_user
    redirect_to sign_in_path unless current_user
  end

  def sign_in_user(user)
    reset_session
    session[:user_id] = user.id
    redirect_to(user.previously_new_record? ? root_path(anchor: "sign") : account_path)
  end
end
