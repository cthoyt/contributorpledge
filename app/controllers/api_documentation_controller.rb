require "yaml"

class ApiDocumentationController < ApplicationController
  SPEC = YAML.safe_load_file(Rails.root.join("public/openapi.yml"))

  def show
    @spec = SPEC
  end
end
