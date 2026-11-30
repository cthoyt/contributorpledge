module IdentitiesHelper
  def sign_in_icon(provider)
    image_tag("#{provider}.svg", alt: "", class: "inline-icon", width: 16, height: 16)
  end
end
