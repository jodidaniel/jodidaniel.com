# frozen_string_literal: true

# Rules scripts/verify-build-artifacts.rb applies to `_media/*.md` entries, kept in a
# file of their own so scripts/test-media-rules.rb can test them without a Jekyll build.
# `scripts/` is excluded from the Jekyll build (_config.yml), so this is never published.

require "cgi"
require_relative "../_plugins/media_order"

module MediaRules
  # Month YYYY, a bare year, or "Ongoing" -- the shapes the owner may type in /admin.
  DATE_DISPLAY_RE = /\A(Ongoing|(January|February|March|April|May|June|July|August|September|October|November|December) \d{4}|\d{4})\z/

  # Jekyll's default slugify pattern (jekyll 4.4.1, Jekyll::Utils::SLUGIFY_DEFAULT_REGEXP).
  SLUGIFY_FALLBACK_RE = /[^\p{M}\p{L}\p{Nd}]+/

  module_function

  # An item the platform's publish test made: flagged, or named `e2e-` after an
  # optional order number. The rule of the theme's exclude_e2e_posts.rb.
  def publish_test_item?(source_path, front_matter)
    return true if front_matter.is_a?(Hash) && front_matter["test_fixture"] == true

    page_slug(source_path, front_matter).match?(/\A(?:\d+-)?e2e-/)
  end

  # The value of an optional text field, "" when the key is absent. Decap writes NO key
  # for an optional text field left blank (issue #338), so absent must mean empty.
  def optional_text(front_matter, key)
    front_matter[key].to_s
  end

  # nil when `date_display` is acceptable, else a short reason. Absent and empty are both
  # fine: the form labels the field "(optional)".
  def date_display_problem(front_matter)
    value = optional_text(front_matter, "date_display")
    return nil if value.empty? || value.match?(DATE_DISPLAY_RE)

    "date_display #{value.inspect} is not Month YYYY, a bare year, or \"Ongoing\""
  end

  # `sort_date` as a Date, or nil when blank. Quoted "YYYY-MM-DD" (the search,
  # hand edits) and the date picker's unquoted form (YAML reads it as a Date)
  # mean the same day; _plugins/media_order.rb orders by it (cms-platform#1178).
  def sort_date(front_matter)
    JodiMediaOrder.date_of(front_matter)
  end

  # nil when `sort_date` is blank or a real day, else a short reason.
  def sort_date_problem(front_matter)
    value = front_matter["sort_date"]
    return nil if value.nil? || value == "" || sort_date(front_matter)

    "sort_date #{value.inspect} is not a real YYYY-MM-DD date"
  end

  # The `:slug` Jekyll puts in `/media/:slug/` for a `_media/<name>.md` file. Uses Jekyll's
  # own slugify when it can be loaded; otherwise an equivalent (the test compares the two
  # whenever Jekyll is installed). Characters such as an em dash are dropped, so the built
  # page is NOT at the raw file name (issue #339).
  # A `slug:` in the front matter wins over the file name, exactly as in Jekyll's UrlDrop
  # (pass the parsed front matter Hash as `front_matter`).
  def page_slug(source_path, front_matter = nil)
    override = front_matter.is_a?(Hash) ? front_matter["slug"] : nil
    name = override.nil? ? File.basename(source_path, ".md") : override.to_s
    begin
      require "jekyll"
      Jekyll::Utils.slugify(name)
    rescue LoadError
      fallback_slug(name)
    end
  end

  # Jekyll default-mode slugify without Jekyll: runs of non-letters/digits become "-",
  # leading/trailing "-" are stripped, then lower-cased.
  def fallback_slug(name)
    name.gsub(SLUGIFY_FALLBACK_RE, "-").gsub(/\A-+|-+\z/, "").downcase
  end

  # The `item.slug` Liquid sees for a `_media/<name>.md` file, as Jekyll 4.4.1's
  # Document#populate_title sets it: a front-matter `slug` wins; otherwise the file
  # name, minus a leading YYYY-MM-DD- date and any trailing dots. Not slugified, unlike
  # the page address `page_slug` gives.
  def item_slug(source_path, front_matter = nil)
    override = front_matter.is_a?(Hash) ? front_matter["slug"] : nil
    return override.to_s unless override.nil?

    name = File.basename(source_path, ".md")
    dated = name.match(/\A\d{2,4}-\d{1,2}-\d{1,2}-(.*)\z/)
    (dated ? dated[1] : name).sub(/\.*\z/, "")
  end

  # True when the home page renders this `_media` item's row: _layouts/home.html gives
  # each row `id="media-{{ item.slug | escape }}"`. The id names one file, so a hidden
  # item that shares its title with a shown one (the same talk given twice) is not
  # mistaken for it, as a title match would be.
  def row_rendered?(html, source_path, front_matter = nil)
    !row_index(html, source_path, front_matter).nil?
  end

  # Where this `_media` item's row starts on the home page, or nil when it is not
  # rendered. Found by the row id, so an item whose title also occurs inside a longer
  # title higher up the page ("Privacy and Security Policies" inside "... Health Data
  # Privacy and Security Policies") is placed where its own row is.
  def row_index(html, source_path, front_matter = nil)
    html.index(%(id="media-#{CGI.escapeHTML(item_slug(source_path, front_matter))}"))
  end

  # True when the home page renders an item with exactly this title. The home layout
  # prints each title as the whole text of one element (`<h3>` for accomplishments),
  # Liquid-escaped, so the title is matched between `>` and `<`. A plain substring test
  # would flag a hidden "Medical Privacy" whenever a shown item's title merely contains
  # those words, and fail the owner's publish.
  def title_rendered?(html, title)
    return false if title.to_s.empty?

    [CGI.escapeHTML(title), title].uniq.any? { |form| html.include?(">#{form}<") }
  end

  # True when the item's own page shows a PDF button: the three conditions in
  # _layouts/media.html (a literal `pdf_public: true`, a `pdf_archive_file`, a
  # lowercase `.pdf` suffix).
  def public_pdf?(front_matter)
    front_matter["pdf_public"] == true && optional_text(front_matter, "pdf_archive_file").end_with?(".pdf")
  end

  # Where the home page's row for a `_media` item links (_layouts/home.html): straight
  # to `article_url`, unless the item has a public PDF, in which case to its own
  # /media/<slug>/ page, the one place the PDF is offered. nil when the item has
  # neither: the row is plain text, not a link (a talk with no page of its own).
  # Unescaped.
  def home_href(source_path, front_matter)
    return "/media/#{page_slug(source_path, front_matter)}/" if public_pdf?(front_matter)

    article = safe_link_url(optional_text(front_matter, "article_url"))
    article.empty? ? nil : article
  end

  SAFE_LINK_SCHEMES = %w[http https mailto].freeze

  # Mirrors the cms-platform-theme gem's `safe_link_url` Liquid filter, which the
  # layouts apply to `article_url`: the stripped value, or "" when its scheme is
  # anything but http, https or mailto (javascript:, data:, ...). The scheme is
  # read as a browser reads it: leading controls and spaces skipped, tabs and
  # newlines ignored.
  def safe_link_url(value)
    value = value.to_s.strip
    return "" if value.empty?

    parsed = value.sub(/\A[\u0000- ]+/, "").delete("\t\n\r")
    scheme = parsed[/\A([A-Za-z][A-Za-z0-9+.\-]*):/, 1]
    return value if scheme.nil?

    SAFE_LINK_SCHEMES.include?(scheme.downcase) ? value : ""
  end

  # Where the built page for a `_media` source file lives under the built site `site_dir`.
  def page_path(site_dir, source_path, front_matter = nil)
    File.join(site_dir, "media", page_slug(source_path, front_matter), "index.html")
  end
end
