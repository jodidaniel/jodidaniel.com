#!/usr/bin/env ruby
# frozen_string_literal: true

# Regression tests for _plugins/weight_order.rb, the `sort_by_weight` filter the
# four weight-ordered sections use (cms-platform#1179). No Jekyll build, no
# network:
#
#   ruby scripts/test-weight-order.rb

require "minitest/autorun"
require "fileutils"
require "tmpdir"

# Liquid lives in the bundle on a CI runner (see test-inline-css.rb).
begin
  require "liquid"
rescue LoadError
  ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../Gemfile", __dir__)
  require "bundler/setup"
  require "liquid"
end

ROOT = File.expand_path("..", __dir__)
require File.join(ROOT, "_plugins", "weight_order.rb")

class WeightOrderTest < Minitest::Test
  def item(path, weight)
    { "relative_path" => path, "weight" => weight, "title" => File.basename(path, ".md") }
  end

  def titles(items) = items.map { |i| i["title"] }

  def test_two_equal_weights_build_in_file_name_order_whatever_the_input_order
    a = item("_expertise/a.md", 2)
    b = item("_expertise/b.md", 2)
    one = item("_expertise/z.md", 1)
    [[a, b, one], [b, a, one], [one, b, a]].each do |input|
      assert_equal %w[z a b], titles(JodiWeightOrder.sort(input))
    end
  end

  def test_fractions_from_the_picker_sort_between_their_neighbors
    items = [item("_x/c.md", 3), item("_x/mid.md", 2.5), item("_x/b.md", 2), item("_x/a.md", 1)]
    assert_equal %w[a b mid c], titles(JodiWeightOrder.sort(items))
  end

  def test_numbers_written_as_strings_and_missing_weights
    items = [item("_x/n.md", nil), item("_x/s.md", "1.5"), item("_x/a.md", 1), item("_x/m.md", nil), item("_x/t.md", 2)]
    assert_equal %w[a s t m n], titles(JodiWeightOrder.sort(items))
  end

  def write(root, rel, weight)
    path = File.join(root, rel)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "---\ntitle: \"#{rel}\"\nweight: #{weight}\n---\n")
  end

  def test_duplicates_names_both_files_sharing_a_weight
    Dir.mktmpdir do |root|
      write(root, "_expertise/1-a.md", 1)
      write(root, "_expertise/b.md", 2.5)
      write(root, "_expertise/c.md", 2.5)
      write(root, "_education/x.md", 2.5) # another section: no clash
      write(root, "_media/m1.md", 1)       # not one of the four
      write(root, "_media/m2.md", 1)
      assert_equal [["_expertise", 2.5, "_expertise/b.md", "_expertise/c.md"]], JodiWeightOrder.duplicates(root)
    end
  end

  def test_duplicates_is_empty_for_the_committed_content
    assert_equal [], JodiWeightOrder.duplicates(ROOT)
  end

  def test_the_liquid_filter_renders_the_same_order
    items = [item("_x/b.md", 2), item("_x/a.md", 2), item("_x/first.md", 0)]
    out = Liquid::Template.parse("{% assign s = items | sort_by_weight %}{% for i in s %}{{ i.title }} {% endfor %}")
                          .render("items" => items)
    assert_equal "first a b", out.strip
  end
end
