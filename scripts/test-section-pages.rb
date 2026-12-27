#!/usr/bin/env ruby
# frozen_string_literal: true

# Tests for _plugins/section_pages.rb: the section pages (/work/, /career/,
# /built/, /writing/) take their title from /admin once the site is live, and
# while it is in coming-soon mode they carry no title, stay out of the sitemap
# and are noindex. No build, no network:
#
#   ruby scripts/test-section-pages.rb

require "minitest/autorun"

# The plugin registers a Jekyll hook when loaded; capture it instead of booting Jekyll.
module Jekyll
  module Hooks
    REGISTERED = []
    def self.register(owner, event, &block)
      REGISTERED << [owner, event, block]
    end
  end
end

require File.expand_path("../_plugins/section_pages.rb", __dir__)

class SectionPagesTest < Minitest::Test
  Page = Struct.new(:data)
  Site = Struct.new(:pages, :data)

  def settings(live)
    {
      "site_live" => live,
      "section_headings" => { "experience_heading" => "Where She's Worked", "media_heading" => "Writing" },
      "section_pages" => { "experience" => { "heading" => "  Her Career  " }, "media" => { "heading" => " " } }
    }
  end

  def pages
    [
      Page.new({ "layout" => "section-page", "section_anchor" => "experience", "title" => "typed" }),
      Page.new({ "layout" => "section-page", "section_anchor" => "media" }),
      Page.new({ "layout" => "home" })
    ]
  end

  def run_hook(live)
    _, _, block = Jekyll::Hooks::REGISTERED.find { |owner, event, _| owner == :site && event == :post_read }
    refute_nil block, "the plugin must register a :site :post_read hook"
    site = Site.new(pages, { "settings" => settings(live) })
    block.call(site)
    site.pages
  end

  def test_live_pages_take_their_own_heading_else_the_home_heading
    career, writing, home = run_hook(true)
    assert_equal "Her Career", career.data["title"]
    assert_equal "Writing", writing.data["title"]
    assert_nil career.data["sitemap"]
    assert_nil career.data["robots"]
    assert_equal({ "layout" => "home" }, home.data)
  end

  def test_coming_soon_pages_have_no_title_no_sitemap_entry_and_noindex
    run_hook(false).first(2).each do |page|
      refute page.data.key?("title"), "a coming-soon section page must carry no title"
      assert_equal false, page.data["sitemap"]
      assert_equal "noindex,nofollow", page.data["robots"]
    end
  end

  def test_a_missing_or_non_boolean_switch_is_coming_soon
    [nil, "true", 1].each do |value|
      page = Page.new({ "layout" => "section-page", "section_anchor" => "media" })
      JodiSectionPages.apply([page], { "site_live" => value })
      assert_equal false, page.data["sitemap"], "site_live #{value.inspect} must keep the page out of the sitemap"
    end
  end

  def test_heading_is_blank_without_settings
    assert_equal "", JodiSectionPages.heading(nil, "media")
    assert_equal "", JodiSectionPages.heading({}, "media")
  end
end
