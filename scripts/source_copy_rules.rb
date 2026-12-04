# frozen_string_literal: true

# Untracked files under the site's source folders, for
# scripts/verify-build-artifacts.rb.
#
# WHY. The verifier's coming-soon-off pass copies only the files `git ls-files`
# lists (copy_source_tree: an allowlist, so no ignored local content such as
# credentials reaches /tmp). A file that exists but is not yet staged -- a new
# `_media/` draft, say -- is therefore built into `_site` and checked by the
# committed pass, but missing from the copy the second pass builds. The two
# passes then check different sites: a draft whose title collides with a live
# row passed locally and failed in CI, where every file is tracked. So the
# verifier stops before either pass runs and names the files. Staging them
# (`git add`) is enough; nothing has to be committed.
#
# Ignored files (`.gitignore`, `.git/info/exclude`, the global excludes file)
# are not reported: they are meant to stay local and Jekyll output never
# includes them by accident. Without usable git metadata the copy walks the
# tree instead of listing it, so nothing is left out and this reports nil.
#
# Unit tests: scripts/test-source-copy-rules.rb.

module SourceCopyRules
  module_function

  # The folders Jekyll builds the site from. The content collections first,
  # then the data, templates, plugins, editor seam and static files.
  SOURCE_DIRS = %w[
    _media _accomplishments _events _experience _expertise _education
    _data _layouts _includes _plugins admin assets
  ].freeze

  # Untracked, not-ignored files under `dirs`, relative to `root`, sorted; nil
  # when `root` has no usable git metadata. Argument array and NUL-delimited
  # output, so no shell string and no file name can be misread.
  def untracked_source_files(root, dirs = SOURCE_DIRS)
    return nil unless File.exist?(File.join(root, ".git"))

    out = IO.popen(
      ["git", "-C", root, "ls-files", "--others", "--exclude-standard", "-z", "--", *dirs],
      err: File::NULL, &:read
    )
    return nil unless $?.success?

    out.force_encoding("UTF-8").split("\0").reject(&:empty?).sort
  rescue SystemCallError
    nil
  end

  def message(files)
    lines = []
    lines << "#{files.size} untracked file(s) under the site's source folders. The coming-soon-off"
    lines << "pass copies only the files git tracks, so these would be in _site but not in the"
    lines << "copy, and the two passes would check different sites:"
    files.each { |f| lines << "  #{f}" }
    lines << "Staging them is enough (git add <file>...); nothing has to be committed. Delete any"
    lines << "you do not mean to ship, then run the verifier again."
    lines.join("\n")
  end
end
