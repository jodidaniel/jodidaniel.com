#!/usr/bin/env ruby
# frozen_string_literal: true

# Unit tests for _plugins/event_dates.rb: an event's dates are ISO Strings
# whether Decap saved them bare (a YAML Date) or quoted. No build, no network:
#
#   ruby scripts/test-event-dates.rb

require "minitest/autorun"
require "date"
require "yaml"
require_relative "../_plugins/event_dates"

class EventDatesTest < Minitest::Test
  def load(text)
    JodiEventDates.normalize!(YAML.safe_load(text, permitted_classes: [Date]))
  end

  def test_a_bare_date_from_decap_becomes_a_string
    data = load("start_date: 2027-01-14\nend_date: 2027-01-15\n")
    assert_equal "2027-01-14", data["start_date"]
    assert_equal "2027-01-15", data["end_date"]
  end

  def test_a_quoted_date_is_left_alone
    data = load(%(start_date: "2026-10-20"\n))
    assert_equal "2026-10-20", data["start_date"]
  end

  def test_an_empty_end_date_stays_empty
    data = load(%(start_date: 2027-01-14\nend_date: ""\n))
    assert_equal "", data["end_date"]
  end

  def test_mixed_spellings_sort_by_date
    rows = [load("start_date: 2027-01-14\n"), load(%(start_date: "2026-12-01"\n))]
    assert_equal %w[2026-12-01 2027-01-14], rows.map { |r| r["start_date"] }.sort
  end
end
