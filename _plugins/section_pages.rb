# frozen_string_literal: true

# The section pages (/work/, /career/, /built/, /writing/): each is a root page
# with `layout: section-page` and `section_anchor: <home section id>`, and its
# heading lives in _data/settings.yml `section_pages.<anchor>.heading`, so
# /admin edits it.
#
# These pages obey coming-soon mode exactly like the home page. The layout
# renders only the coming-soon shell while `site_live` is false; this hook does
# the two things a layout cannot:
#
#   * coming-soon: `sitemap: false` and `robots: noindex,nofollow`, so
#     jekyll-sitemap lists none of them and no page variable carries a heading;
#   * live: `title` from the page's heading (else the home section heading), so
#     {% seo %} prints "<heading> | <site name>" without a hand-typed title.
#
# Runs at :post_read, before any generator (jekyll-sitemap) or renderer.
# Unit tests: scripts/test-section-pages.rb

module JodiSectionPages
  LAYOUT = "section-page"

  # The heading a section page shows: its own, else the home section's.
  def self.heading(settings, anchor)
    return "" unless settings.is_a?(Hash)

    own = settings.dig("section_pages", anchor, "heading")
    return own.strip if own.is_a?(String) && !own.strip.empty?

    home = settings.dig("section_headings", "#{anchor}_heading")
    home.is_a?(String) ? home.strip : ""
  end

  def self.apply(pages, settings)
    live = settings.is_a?(Hash) && settings["site_live"] == true
    pages.each do |page|
      next unless page.data["layout"] == LAYOUT

      anchor = page.data["section_anchor"].to_s
      if live
        title = heading(settings, anchor)
        page.data["title"] = title unless title.empty?
      else
        page.data.delete("title")
        page.data["sitemap"] = false
        page.data["robots"] = "noindex,nofollow"
      end
    end
  end
end

# Guarded so scripts/verify-build-artifacts.rb can load the module without Jekyll.
if defined?(Jekyll::Hooks)
  Jekyll::Hooks.register :site, :post_read do |site|
    JodiSectionPages.apply(site.pages, site.data["settings"])
  end
end
