#!/usr/bin/env ruby
# frozen_string_literal: true

# Regression tests for scripts/source_copy_rules.rb, the check that stops
# scripts/verify-build-artifacts.rb when a file under a source folder is not
# tracked (so the coming-soon-off copy would leave it out). Each test makes a
# throwaway git repo in a temp directory; nothing is committed, no network:
#
#   ruby scripts/test-source-copy-rules.rb

require "minitest/autorun"
require "fileutils"
require "tmpdir"
require_relative "source_copy_rules"

class SourceCopyRulesTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir("source-copy-rules-")
    git("init", "-q")
    write(".gitignore", "_site/\nassets/*.local\n")
    write("_media/live-item.md", "---\ntitle: Live item\n---\n")
    git("add", "--", ".gitignore", "_media/live-item.md")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def git(*args)
    system("git", "-C", @dir, *args, exception: true)
  end

  def write(rel, body = "x\n")
    path = File.join(@dir, rel)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  def untracked
    SourceCopyRules.untracked_source_files(@dir)
  end

  def test_a_tracked_tree_reports_nothing
    assert_equal [], untracked
  end

  # The case that slipped through: a new draft that exists but is not staged.
  def test_an_untracked_draft_is_reported_and_staging_it_clears_it
    write("_media/new-draft.md", "---\ntitle: New draft\npublished: false\n---\n")
    assert_equal ["_media/new-draft.md"], untracked

    git("add", "--", "_media/new-draft.md")
    assert_equal [], untracked
  end

  def test_every_source_folder_is_checked
    expected = SourceCopyRules::SOURCE_DIRS.map { |d| "#{d}/untracked-file.md" }
    expected.each { |rel| write(rel) }
    assert_equal expected.sort, untracked
  end

  def test_ignored_files_are_not_reported
    write("_site/index.html")
    write("assets/notes.local")
    assert_equal [], untracked
  end

  def test_files_outside_the_source_folders_are_not_reported
    write("scratch-notes.txt")
    write("docs/new-page.md")
    write("scripts/new-tool.rb")
    assert_equal [], untracked
  end

  def test_names_with_spaces_and_non_ascii_come_back_whole
    write("_media/a draft – ü.md")
    assert_equal ["_media/a draft – ü.md"], untracked
  end

  def test_no_git_metadata_reports_nil
    Dir.mktmpdir("source-copy-rules-nogit-") do |plain|
      FileUtils.mkdir_p(File.join(plain, "_media"))
      File.write(File.join(plain, "_media", "x.md"), "x\n")
      assert_nil SourceCopyRules.untracked_source_files(plain)
    end
  end

  def test_message_names_each_file_and_says_staging_is_enough
    msg = SourceCopyRules.message(["_media/one.md", "_accomplishments/two.md"])
    assert_includes msg, "  _media/one.md\n"
    assert_includes msg, "  _accomplishments/two.md\n"
    assert_match(/Staging them is enough \(git add/, msg)
    assert_match(/nothing has to be committed/, msg)
  end
end
