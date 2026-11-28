module PledgeVersionsHelper
  def render_pledge(text)
    renderer = Redcarpet::Render::HTML.new(escape_html: true, safe_links_only: true)
    sanitize Redcarpet::Markdown.new(renderer).render(text)
  end
end
