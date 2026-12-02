#!/usr/bin/env ruby
# frozen_string_literal: true

# Regression test for issue #360: fixed page chrome must not cover text.
#
#   ruby scripts/test-back-to-top-clearance.rb
#
# The back-to-top link used to float over the cards, and on phones it covered
# card text. It now sits inside the running head, a bar fixed to the top of
# the viewport, so it can no longer overlap a card. The same bug has one way
# left to come back: something scrolled to (a section from the contents list,
# a media row from its item page's back link) landing UNDER that bar. So every
# scroll target leaves at least the bar's height above itself, at the desktop
# and the phone bar heights. Everything is in rem. No build, no browser, no
# network. Stdlib only.

require "minitest/autorun"

class BackToTopClearanceTest < Minitest::Test
  CSS = File.expand_path("../assets/css/jodidaniel.css", __dir__)
  LAYOUT = File.expand_path("../_layouts/home.html", __dir__)

  def css
    @css ||= File.read(CSS, encoding: "UTF-8").gsub(%r{/\*.*?\*/}m, "")
  end

  # Every rem value `property` takes in a `selector { ... }` block, at any width.
  def rems(selector, property)
    css.scan(/(?:\A|[}{])\s*#{Regexp.escape(selector)}\s*\{([^}]*)\}/m).flatten.filter_map do |body|
      value = body[/(?:\A|[\s;])#{property}\s*:\s*([0-9.]+)rem\s*;/, 1]
      value && Float(value)
    end
  end

  def test_back_to_top_lives_in_the_running_head
    layout = File.read(LAYOUT, encoding: "UTF-8")
    bar = layout[/<div class="running-head".*?<script>/m]
    refute_nil bar, "the running head is gone from _layouts/home.html"
    assert_includes bar, 'id="back-to-top"', "the back-to-top link must sit inside the running head, not float over the page (#360)"
    assert_match(/\.running-head\s*\{[^}]*position:\s*fixed/m, css)
    assert_empty css.scan(/\.back-to-top\s*\{[^}]*position:\s*fixed/m), ".back-to-top must not be fixed on its own (#360)"
  end

  def test_scroll_targets_clear_the_running_head
    bar_heights = rems(".running-row", "height")
    refute_empty bar_heights, ".running-row needs a rem height"
    tallest = bar_heights.max
    { ".sec" => "a section", ".media-list li" => "a media row", ".media-category" => "a media category" }.each do |selector, what|
      margin = rems(selector, "scroll-margin-top").min
      refute_nil margin, "#{selector} needs a scroll-margin-top so #{what} does not land under the running head"
      assert_operator margin, :>=, tallest, "#{what} scrolls to #{margin}rem from the top but the running head is #{tallest}rem tall (#360)"
    end
  end
end
