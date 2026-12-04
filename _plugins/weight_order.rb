# frozen_string_literal: true

# {{ site.expertise | sort_by_weight }} -- a folder collection in the order
# /admin's "Position in the list" picker shows it (cms-platform#1179).
#
# WHY. Liquid's `sort: 'weight'` does not promise an order for two items with
# the same weight, so a hand edit (or an agent) that gave two items one number
# could build them in either order. The picker never saves a number another
# item has, but a commit made outside /admin can. This sorts by weight and
# breaks a tie on file name, so every build lists a section the same way.
# Items with no number come last (as Liquid's sort puts nil last), also by
# file name. Weights may be fractions: the picker writes the midpoint between
# two neighbors.
#
# scripts/verify-build-artifacts.rb separately fails a build where two items in
# one of the four sections share a weight, naming both files.
#
# Unit tests: scripts/test-weight-order.rb.

require "yaml"
require "date"

module JodiWeightOrder
  module_function

  def number(value)
    case value
    when Numeric then value.to_f.finite? ? value.to_f : nil
    when String then Float(value.strip, exception: false)
    end
  end

  def field(item, key)
    item.respond_to?(:[]) ? item[key] : nil
  rescue StandardError
    nil
  end

  # The file name the tie is broken on: the document's path inside the site.
  def name_of(item)
    (field(item, "relative_path") || field(item, "path") || "").to_s
  end

  def sort(items)
    Array(items).sort_by do |item|
      w = number(field(item, "weight"))
      [w.nil? ? 1 : 0, w || 0.0, name_of(item)]
    end
  end

  # The four sections the /admin position picker orders.
  SECTIONS = %w[_expertise _experience _accomplishments _education].freeze

  # Pairs of files in one section folder that share a weight, as
  # [[folder, weight, file_a, file_b], ...], file names relative to root.
  # Read from the source front matter, so a hidden item (`published: false`)
  # counts too: the picker lists it, and it would collide on the day it is shown.
  def duplicates(root, folders = SECTIONS)
    found = []
    folders.each do |folder|
      seen = {}
      Dir[File.join(root, folder, "*.md")].sort.each do |path|
        m = File.read(path, encoding: "utf-8").match(/\A---\s*\n(.*?)\n---/m)
        next unless m
        fm = YAML.safe_load(m[1], permitted_classes: [Date, Time]) || {}
        w = number(fm["weight"])
        next if w.nil?
        rel = path.delete_prefix("#{root}/")
        if seen.key?(w)
          found << [folder, w, seen[w], rel]
        else
          seen[w] = rel
        end
      end
    end
    found
  end

  module Filter
    def sort_by_weight(input)
      JodiWeightOrder.sort(input)
    end
  end
end

Liquid::Template.register_filter(JodiWeightOrder::Filter) if defined?(Liquid::Template)
