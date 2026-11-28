class SignInMailer < ActionMailer::Base
  def magic_link(address, token)
    mail(to: address, subject: "Sign in to the Contributor Pledge",
         body: "Confirm your sign-in using this link within 15 minutes.\n\n#{confirm_magic_links_url(token: token)}\n")
  end
end
