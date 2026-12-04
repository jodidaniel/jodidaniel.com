#!/usr/bin/env ruby
# frozen_string_literal: true

# Copy-consistency checks on the content files (jodidaniel/jodidaniel.com#26 copy nits).
# No build, no network:
#
#   ruby scripts/test-content-copy.rb
#
# House style these pin:
#   * "D.C." with periods, matching "U.S.", "J.D.", "M.P.H.", "B.A." elsewhere in the copy.
#   * Year ranges and "Present" use an en dash, no spaces ("2015–2025"), not a hyphen.
#   * Titles read "Must Be", not "Must be", in title case.
#   * Each Writing/Talks/Press item has a real date (or is "Ongoing"), which orders its category.
#
# `_events/` is deliberately NOT scanned: events are ordered by `start_date`, and their
# copy is owned by the past-events work.

require "minitest/autorun"
require "yaml"
require "date"
require_relative "../_plugins/media_order"

class ContentCopyTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SCANNED_DIRS = %w[_data _experience _media _accomplishments _expertise _education].freeze
  MONTHS = Date::MONTHNAMES.compact.freeze

  def self.front_matter(path)
    parts = File.read(path, encoding: "utf-8").split(/^---\s*$/, 3)
    return nil if parts.length < 3

    YAML.safe_load(parts[1], aliases: true, permitted_classes: [Date, Time])
  end

  def item_files(dir)
    Dir.glob(File.join(ROOT, dir, "*.md")).sort
  end

  # Every string value in the scanned content, with where it came from.
  def each_string(node, label, &blk)
    case node
    when String then blk.call(label, node)
    when Hash then node.each { |k, v| each_string(v, "#{label}.#{k}", &blk) }
    when Array then node.each_with_index { |v, i| each_string(v, "#{label}[#{i}]", &blk) }
    end
  end

  def scanned_strings
    out = []
    SCANNED_DIRS.each do |dir|
      Dir.glob(File.join(ROOT, dir, "*.{md,yml}")).sort.each do |path|
        data = path.end_with?(".yml") ? YAML.safe_load_file(path, aliases: true) : self.class.front_matter(path)
        each_string(data, File.join(dir, File.basename(path)), &->(l, s) { out << [l, s] })
      end
    end
    out
  end

  def test_washington_dc_uses_periods
    bad = scanned_strings.select { |_, s| s.match?(/\bDC\b/) }
    assert_empty bad.map(&:first), 'write "Washington, D.C." (with periods), the form the rest of the copy uses'
  end

  def test_experience_periods_use_en_dash_without_spaces
    item_files("_experience").each do |path|
      period = self.class.front_matter(path)["period"].to_s
      refute_match(/\s-\s|\d-\d|-Present/, period, "#{File.basename(path)} period #{period.inspect} needs an en dash")
      if period.match?(/\d{4}.\d|Present/)
        assert_match(/\A\d{4}–(\d{4}|Present)\z/, period, "#{File.basename(path)} period #{period.inspect}")
      end
    end
  end

  def test_titles_say_must_be
    bad = scanned_strings.select { |l, s| l.include?(".title") && s.match?(/\b[Mm]ust be\b/) && !s.match?(/\bMust Be\b/) }
    assert_empty bad.map(&:first), 'title case is "Must Be"'
  end

  # cms-platform#1178: the date orders each Writing/Talks/Press category, so
  # there is no number to keep in step. Every item, drafts included, has a real
  # date or none; a typed "Show the date as" that names a month and year agrees
  # with the date, so the page never shows one date and sorts by another.
  def test_media_dates_are_real_and_agree_with_the_shown_date
    item_files("_media").each do |path|
      name = File.basename(path)
      fm = self.class.front_matter(path)
      refute fm.key?("weight"), "#{name} still has a weight; the date orders media now"
      value = fm["sort_date"]
      next if value.nil? || value == ""

      day = JodiMediaOrder.date_of(fm)
      refute_nil day, "#{name} sort_date #{value.inspect} is not a real YYYY-MM-DD date"
      shown = fm["date_display"].to_s
      if (m = shown.match(/\A(#{MONTHS.join('|')}) (\d{4})\z/))
        assert_equal [m[2].to_i, MONTHS.index(m[1]) + 1], [day.year, day.month], "#{name}: #{shown.inspect} vs #{value}"
      elsif shown.match?(/\A\d{4}\z/)
        assert_equal shown.to_i, day.year, "#{name}: #{shown.inspect} vs #{value}"
      end
    end
  end

  # Only something ongoing has no date, and it is listed first in its category.
  def test_only_ongoing_items_have_no_date
    item_files("_media").each do |path|
      fm = self.class.front_matter(path)
      next if JodiMediaOrder.date_of(fm)

      assert_equal "Ongoing", fm["date_display"].to_s, "#{File.basename(path)} has no date; pick one in /admin"
    end
  end
end
