#!/usr/bin/env ruby
# frozen_string_literal: true

# Regression tests for scripts/media_rules.rb, the rules scripts/verify-build-artifacts.rb
# applies to `_media/*.md` entries (issues #338, #339). No build, no network:
#
#   ruby scripts/test-media-rules.rb
#
# If Jekyll is installed the slug tests also compare against Jekyll's own slugify, so a
# Jekyll upgrade that changes `:slug` fails here rather than as a mystery 404 on a PR.

require "minitest/autorun"
require "date"
require "tmpdir"
require "fileutils"
require_relative "media_rules"

class MediaRulesTest < Minitest::Test
  EM_DASH_FILE = "/repo/_media/99-zz-test-—-delete-me.md"

  # --- #338: a blank optional field is an absent key ------------------------------------

  def test_missing_optional_fields_read_as_empty
    fm = { "category" => "Press Coverage", "title" => "T", "sort_date" => "2026-01-01" }
    %w[date_display link_label pdf_archive_file pdf_label].each do |key|
      assert_equal "", MediaRules.optional_text(fm, key), "#{key} absent should read as empty"
    end
  end

  def test_present_optional_fields_keep_their_value
    fm = { "date_display" => "April 2025", "pdf_label" => nil, "link_label" => "" }
    assert_equal "April 2025", MediaRules.optional_text(fm, "date_display")
    assert_equal "", MediaRules.optional_text(fm, "pdf_label")
    assert_equal "", MediaRules.optional_text(fm, "link_label")
  end

  # --- cms-platform#1178: the date orders media -----------------------------------------

  def test_sort_date_may_be_blank_quoted_or_the_pickers_unquoted_date
    [{}, { "sort_date" => "" }, { "sort_date" => nil }, { "sort_date" => "2026-05-14" },
     { "sort_date" => Date.new(2026, 5, 14) }].each do |fm|
      assert_nil MediaRules.sort_date_problem(fm), fm.inspect
    end
    assert_equal Date.new(2026, 5, 14), MediaRules.sort_date("sort_date" => "2026-05-14")
  end

  def test_a_sort_date_that_is_not_a_real_day_is_a_problem
    ["2026-02-30", "May 2026", "2026-5-1", 2026].each do |bad|
      refute_nil MediaRules.sort_date_problem("sort_date" => bad), bad.inspect
    end
  end

  def test_front_matter_without_date_display_passes_the_date_rule
    assert_nil MediaRules.date_display_problem({ "title" => "T" })
    assert_nil MediaRules.date_display_problem({ "date_display" => "" })
    assert_nil MediaRules.date_display_problem({ "date_display" => "April 2025" })
    assert_nil MediaRules.date_display_problem({ "date_display" => "1997" })
    assert_nil MediaRules.date_display_problem({ "date_display" => "Ongoing" })
  end

  def test_malformed_date_display_still_fails
    refute_nil MediaRules.date_display_problem({ "date_display" => "Apr 2025" })
  end

  # --- #339: the built page lives at Jekyll's slug, not the raw file name ---------------

  def test_home_row_links_straight_to_the_article
    fm = { "article_url" => "https://example.com/a?x=1&y=2", "pdf_archive_file" => "a.pdf", "pdf_public" => false }
    assert_equal "https://example.com/a?x=1&y=2", MediaRules.home_href("/repo/_media/1-a.md", fm)
  end

  def test_home_row_keeps_the_item_page_for_a_public_pdf
    pdf = { "article_url" => "https://example.com/a", "pdf_archive_file" => "a.pdf", "pdf_public" => true }
    assert_equal "/media/1-a/", MediaRules.home_href("/repo/_media/1-a.md", pdf)
    no_article = { "pdf_archive_file" => "a.pdf", "pdf_public" => true }
    assert_equal "/media/1-a/", MediaRules.home_href("/repo/_media/1-a.md", no_article)
  end

  # A talk with no page of its own: the row is plain text, not a link to an item
  # page that would only repeat the row. Decap writes no key for a blank field.
  def test_home_row_without_an_article_or_public_pdf_is_not_a_link
    [
      { "title" => "T" },
      { "article_url" => "" },
      { "article_url" => "   " },
      { "article_url" => nil },
      { "pdf_archive_file" => "a.pdf", "pdf_public" => false },
    ].each do |fm|
      assert_nil MediaRules.home_href("/repo/_media/1-a.md", fm), fm.inspect
    end
  end

  # The layouts drop an article link whose scheme could run script (the gem's
  # safe_link_url filter); the row is then plain text, as with no link at all.
  def test_home_row_with_a_script_scheme_is_not_a_link
    ["javascript:alert(1)", " JavaScript:alert(1)", "java\tscript:alert(1)", "data:text/html,x", "vbscript:x"].each do |url|
      assert_nil MediaRules.home_href("/repo/_media/1-a.md", { "article_url" => url }), url.inspect
    end
  end

  def test_home_row_keeps_web_mail_and_site_links
    ["https://example.com/a", "http://example.com/a", "mailto:a@example.com", "/media/x/", "//example.com/a"].each do |url|
      assert_equal url, MediaRules.home_href("/repo/_media/1-a.md", { "article_url" => url }), url.inspect
    end
  end

  def test_a_pdf_the_item_page_would_not_offer_does_not_keep_the_item_page
    [
      { "pdf_archive_file" => "a.PDF", "pdf_public" => true },
      { "pdf_archive_file" => "a.pdf", "pdf_public" => "true" },
      { "pdf_public" => true },
    ].each do |extra|
      fm = { "article_url" => "https://example.com/a" }.merge(extra)
      assert_equal "https://example.com/a", MediaRules.home_href("/repo/_media/1-a.md", fm), extra.inspect
    end
  end

  def test_slug_drops_em_dash_like_jekyll
    assert_equal "99-zz-test-delete-me", MediaRules.page_slug(EM_DASH_FILE)
  end

  def test_slug_of_plain_names_is_unchanged
    assert_equal "1-fda-amicus", MediaRules.page_slug("/repo/_media/1-fda-amicus.md")
  end

  def test_front_matter_slug_overrides_file_name
    fm = { "slug" => "My Custom—Slug" }
    assert_equal "my-custom-slug", MediaRules.page_slug(EM_DASH_FILE, fm)
    assert_equal "/site/media/my-custom-slug/index.html", MediaRules.page_path("/site", EM_DASH_FILE, fm)
    assert_equal "99-zz-test-delete-me", MediaRules.page_slug(EM_DASH_FILE, { "title" => "T" })
  end

  def test_slug_matches_jekyll_slugify_when_available
    begin
      require "jekyll"
    rescue LoadError
      skip "jekyll not installed"
    end
    ["99-zz-test-—-delete-me", "1-fda-amicus", "a_b.c—d", "Curly “quotes” here", "café-☕-x", "--lead-and-trail--"].each do |name|
      assert_equal Jekyll::Utils.slugify(name), MediaRules.page_slug("#{name}.md"), name
      assert_equal Jekyll::Utils.slugify(name), MediaRules.fallback_slug(name), "fallback: #{name}"
    end
  end

  def test_page_found_at_jekyll_slug_address
    Dir.mktmpdir do |site|
      dir = File.join(site, "media", "99-zz-test-delete-me")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "index.html"), "<html></html>")
      assert File.exist?(MediaRules.page_path(site, EM_DASH_FILE))
    end
  end

  def test_genuinely_missing_page_is_still_missing
    Dir.mktmpdir do |site|
      refute File.exist?(MediaRules.page_path(site, EM_DASH_FILE))
      # A page at the raw (unslugged) address is not where Jekyll builds it.
      raw = File.join(site, "media", "99-zz-test-—-delete-me")
      FileUtils.mkdir_p(raw)
      File.write(File.join(raw, "index.html"), "")
      refute File.exist?(MediaRules.page_path(site, EM_DASH_FILE))
    end
  end

  # --- a hidden media item is found by its row id, so a shared title is not a leak ---

  def test_item_slug_follows_jekyll_populate_title
    assert_equal "2005-ahla-teleconference", MediaRules.item_slug("/repo/_media/2005-ahla-teleconference.md")
    assert_equal "talk", MediaRules.item_slug("/repo/_media/2005-02-01-talk.md"), "a dated name loses its date"
    assert_equal "a.b", MediaRules.item_slug("/repo/_media/a.b...md")
    assert_equal "Custom", MediaRules.item_slug("/repo/_media/x.md", { "slug" => "Custom" })
  end

  def test_row_rendered_tells_apart_two_items_with_one_title
    html = %(<li id="media-2005-ahla-annual"><span class="m-title">Interoperable Electronic Health Records</span></li>)
    assert MediaRules.row_rendered?(html, "/repo/_media/2005-ahla-annual.md")
    refute MediaRules.row_rendered?(html, "/repo/_media/2005-ahla-teleconference.md"), "same title, different file"
    assert MediaRules.row_rendered?(%(<li id="media-a&amp;b">), "/repo/_media/a&b.md"), "escaped as Liquid writes it"
  end

  def test_row_index_places_an_item_by_its_row_not_by_its_title
    html = %(<li id="media-senate-help"><span class="m-title">AI and Health Data Privacy and Security Policies</span></li>) +
           %(<li id="media-2008-paris"><span class="m-title">Privacy and Security Policies</span></li>)
    assert_operator MediaRules.row_index(html, "/repo/_media/2008-paris.md"), :>,
                    MediaRules.row_index(html, "/repo/_media/senate-help.md"),
                    "the short title also occurs inside the first row's title"
    assert_operator MediaRules.row_index(html, "/repo/_media/2008-paris.md"), :>, html.index("Privacy and Security Policies")
    assert_nil MediaRules.row_index(html, "/repo/_media/not-shown.md")
  end

  # --- a hidden item's title is matched as a whole rendered title, not a substring ---

  def test_title_rendered_matches_whole_title_element_only
    html = %(<li><span class="m-title">HIPAA Privacy Regulations: 2002 Modifications</span></li>) +
           %(<h3>Health IT &amp; Privacy</h3><span class="m-title">It&#39;s &quot;Here&quot;</span>)
    assert MediaRules.title_rendered?(html, "HIPAA Privacy Regulations: 2002 Modifications")
    refute MediaRules.title_rendered?(html, "HIPAA Privacy Regulations"), "a shown title that merely contains a hidden one is not the hidden one"
    assert MediaRules.title_rendered?(html, "Health IT & Privacy"), "escaped ampersand"
    assert MediaRules.title_rendered?(html, %(It's "Here")), "escaped quotes, as Liquid's escape writes them"
    refute MediaRules.title_rendered?(html, "")
  end

  # --- the platform's publish test items (cms-platform#1367) ---

  def test_publish_test_items_are_known_by_flag_or_name
    assert MediaRules.publish_test_item?("/repo/_media/ordinary.md", { "test_fixture" => true })
    assert MediaRules.publish_test_item?("/repo/_media/e2e-publish-loop-1.md", {})
    assert MediaRules.publish_test_item?("/repo/_media/0-e2e-publish-loop-1.md", nil)
    refute MediaRules.publish_test_item?("/repo/_media/1-why-e2e-tests-matter.md", { "test_fixture" => false })
    refute MediaRules.publish_test_item?("/repo/_media/2018-jama.md", {})
  end
end
