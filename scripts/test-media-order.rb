#!/usr/bin/env ruby
# frozen_string_literal: true

# Unit tests for _plugins/media_order.rb: Writing, talks & press items are
# listed "Ongoing" first, then newest date first, other undated last, ties by
# file name (cms-platform#1178).
# No build, no network:
#
#   ruby scripts/test-media-order.rb

require "minitest/autorun"
require "date"
require_relative "../_plugins/media_order"

class MediaOrderTest < Minitest::Test
  include JodiMediaOrder::Filter

  def names(items)
    JodiMediaOrder.order(items).map(&:first)
  end

  def test_newest_date_first
    items = [["a.md", { "sort_date" => "2024-01-05" }], ["b.md", { "sort_date" => "2026-05-01" }],
             ["c.md", { "sort_date" => "2025-12-31" }]]
    assert_equal %w[b.md c.md a.md], names(items)
  end

  def test_an_item_with_no_date_is_last
    items = [["blog.md", { "sort_date" => nil }], ["a.md", { "sort_date" => "1997-06-01" }],
             ["b.md", {}], ["c.md", { "sort_date" => "" }], ["d.md", { "sort_date" => "2026-01-01" }]]
    assert_equal %w[d.md a.md b.md blog.md c.md], names(items)
  end

  def test_an_ongoing_item_is_first_even_with_a_date
    items = [["a.md", { "sort_date" => "2026-11-20" }], ["blog.md", { "date_display" => "Ongoing" }],
             ["b.md", {}], ["series.md", { "date_display" => " ongoing ", "sort_date" => "2001-01-01" }]]
    assert_equal %w[blog.md series.md a.md b.md], names(items)
  end

  def test_the_filter_reads_ongoing_from_documents
    docs = [{ "sort_date" => "2026-01-01", "relative_path" => "_media/post.md" },
            { "date_display" => "Ongoing", "relative_path" => "_media/blog.md" }]
    assert_equal %w[_media/blog.md _media/post.md], newest_first(docs).map { |d| d["relative_path"] }
  end

  def test_the_same_date_is_ordered_by_file_name_every_time
    items = [["z.md", { "sort_date" => "2025-05-01" }], ["a.md", { "sort_date" => "2025-05-01" }],
             ["m.md", { "sort_date" => "2025-05-01" }]]
    first = names(items)
    assert_equal %w[a.md m.md z.md], first
    5.times { assert_equal first, names(items.shuffle(random: Random.new(1))) }
    assert_equal first, names(items.reverse)
  end

  def test_an_unquoted_date_means_the_same_day_as_the_string
    items = [["a.md", { "sort_date" => Date.new(2025, 5, 2) }], ["b.md", { "sort_date" => "2025-05-03" }],
             ["c.md", { "sort_date" => "2025-05-01" }]]
    assert_equal %w[b.md a.md c.md], names(items)
  end

  def test_a_value_that_is_not_a_real_date_counts_as_no_date
    %w[2025-02-30 2025-5-1 May\ 2025 20250501].each do |bad|
      assert_nil JodiMediaOrder.date_of("sort_date" => bad), bad
    end
    assert_nil JodiMediaOrder.date_of("sort_date" => 2025)
  end

  def test_the_filter_orders_documents_and_hashes
    docs = [{ "sort_date" => "2020-01-01", "relative_path" => "_media/old.md" },
            { "sort_date" => "2026-01-01", "relative_path" => "_media/new.md" }]
    assert_equal %w[_media/new.md _media/old.md], newest_first(docs).map { |d| d["relative_path"] }
    assert_nil newest_first(nil)
  end

  def test_media_when_prefers_the_typed_text_then_the_month_and_year
    assert_equal "2018", media_when("date_display" => "2018", "sort_date" => "2018-06-01")
    assert_equal "May 2026", media_when("date_display" => "", "sort_date" => "2026-05-14")
    assert_equal "May 2026", media_when("sort_date" => Date.new(2026, 5, 14))
    assert_equal "Ongoing", media_when("date_display" => " Ongoing ")
    assert_equal "", media_when({})
  end

  def test_media_year_is_ongoing_then_the_year_then_blank
    assert_equal "Ongoing", media_year("date_display" => " Ongoing ", "sort_date" => "2019-01-01")
    assert_equal "2018", media_year("date_display" => "Spring 2018", "sort_date" => "2018-06-01")
    assert_equal "2026", media_year("sort_date" => Date.new(2026, 5, 14))
    assert_equal "", media_year("date_display" => "2018")
    assert_equal "", media_year("sort_date" => "not a date")
  end
end
