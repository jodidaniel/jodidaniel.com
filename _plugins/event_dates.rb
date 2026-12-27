# frozen_string_literal: true

# Makes every Upcoming Events `start_date` / `end_date` a "YYYY-MM-DD" String
# before any page renders.
#
# Decap's `string` widget saves `start_date: 2027-01-14` WITHOUT quotes, and
# YAML reads that as a Date, while a hand-quoted "2027-01-14" stays a String.
# `site.events | sort: 'start_date'` (_layouts/home.html) cannot compare a
# Date with a String, and `data-event-end` must be the ISO text the browser
# compares, so both spellings are turned into the same String here.
#
# Unit tests: scripts/test-event-dates.rb

require "date"

module JodiEventDates
  KEYS = %w[start_date end_date].freeze

  # Rewrites a Date value under KEYS to its ISO String, in place.
  def self.normalize!(data)
    KEYS.each do |key|
      data[key] = data[key].iso8601 if data[key].is_a?(Date)
    end
    data
  end
end

if defined?(Jekyll::Generator)
  module JodiEventDates
    class Generator < Jekyll::Generator
      priority :highest

      def generate(site)
        events = site.collections["events"]
        events&.docs&.each { |doc| JodiEventDates.normalize!(doc.data) }
      end
    end
  end
end
