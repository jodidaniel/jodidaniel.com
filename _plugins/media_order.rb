# frozen_string_literal: true

# Orders the Writing, talks & press items by their date, newest first, so
# nobody types an order number (cms-platform#1178):
#
#   {% assign items = site.media | where: "category", cat | newest_first %}
#   {{ item | media_when }}   the date as the page shows it
#   {{ item | media_year }}   its group on /writing/: "Ongoing", a year, or ""
#
# The rule, in full:
#   * anything "Ongoing" (`date_display`, such as the Data Advisor blog as a
#     whole) is listed first, so a standing series sits above its own posts;
#   * then newest `sort_date` first;
#   * any other item with no date is listed last;
#   * items with the same date, or with no date, are listed by file name, A
#     to Z, so the order is the same on every build. Liquid's own `sort` does
#     not promise to keep equal items in place, which is why this is a plugin.
#
# `sort_date` is a "YYYY-MM-DD" string. The editor's date picker may save it
# without quotes, which YAML reads as a Date; both are accepted and mean the
# same day. Anything else counts as no date (and scripts/test-content-copy.rb
# fails the build over it, so it never reaches the site silently).
#
# `media_when` prints `date_display` when the owner typed one (for "2018" or
# "Ongoing"), else the month and year of `sort_date` ("May 2026").
#
# Unit tests: scripts/test-media-order.rb

require "date"

module JodiMediaOrder
  KEY = "sort_date"
  DATE_RE = /\A\d{4}-\d{2}-\d{2}\z/

  # The item's date as a Date, or nil when it has none or it is not a date.
  def self.date_of(data)
    value = data[KEY]
    return value if value.is_a?(Date)
    return nil unless value.is_a?(String) && value.match?(DATE_RE)

    Date.iso8601(value)
  rescue Date::Error
    nil
  end

  # True when the owner typed "Ongoing" as the date to show.
  def self.ongoing?(data)
    data["date_display"].to_s.strip.casecmp?("Ongoing")
  end

  # `items` are [file name, front matter, ...] arrays; returns them in page
  # order. Extra elements ride along untouched.
  def self.order(items)
    items.sort_by do |name, data|
      day = date_of(data)
      rank = if ongoing?(data) then 0 elsif day then 1 else 2 end
      [rank, rank == 1 ? -day.jd : 0, name.to_s]
    end
  end

  # The two keys this reads, from a Jekyll::Document, a Liquid drop of one, or
  # a plain Hash (the tests). Only these keys are read: a drop's to_h would
  # render the document's content and excerpt.
  def self.data_of(item)
    source = item.respond_to?(:data) ? item.data : item
    return {} unless source.respond_to?(:[])

    { KEY => source[KEY], "date_display" => source["date_display"] }
  end

  def self.name_of(item)
    return item.basename.to_s if item.respond_to?(:basename)
    return "" unless item.respond_to?(:[])

    File.basename((item["relative_path"] || item["path"]).to_s)
  end

  module Filter
    def newest_first(items)
      return items unless items.respond_to?(:map)

      rows = items.map { |i| [JodiMediaOrder.name_of(i), JodiMediaOrder.data_of(i), i] }
      JodiMediaOrder.order(rows).map(&:last)
    end

    def media_when(item)
      data = JodiMediaOrder.data_of(item)
      typed = data["date_display"].to_s.strip
      return typed unless typed.empty?

      day = JodiMediaOrder.date_of(data)
      day ? day.strftime("%B %Y") : ""
    end

    # The heading of the item's group on /writing/: the owner's own "Ongoing"
    # text, else the year of `sort_date`, else "" (the page's undated label).
    # Same ranks as `order`, so the groups come out in list order.
    def media_year(item)
      data = JodiMediaOrder.data_of(item)
      return data["date_display"].to_s.strip if JodiMediaOrder.ongoing?(data)

      day = JodiMediaOrder.date_of(data)
      day ? day.year.to_s : ""
    end
  end
end

Liquid::Template.register_filter(JodiMediaOrder::Filter) if defined?(Liquid::Template)
