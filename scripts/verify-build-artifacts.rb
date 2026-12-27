#!/usr/bin/env ruby
# frozen_string_literal: true

require "yaml"
require "date"

# Lightweight build-artifact assertion for the platform-chrome fixes that
# jodidaniel.com owns (issues #28, #31). jodidaniel ships no JS/Playwright
# harness in-repo (the full e2e suite is checked out from the cms-platform
# gem at CI time and excluded from the build), so this is a self-contained
# pure-Ruby check — no extra toolchain beyond the Ruby already required to
# build the site.
#
#   bundle exec jekyll build
#   ruby scripts/verify-build-artifacts.rb
#
# It is TDD-shaped: it FAILS on a build of plain `main` (no /preview/, no
# 404.html, and the gem's "AD" logo leaking) and PASSES once the fixes land.
# `scripts/` is excluded from the Jekyll build (_config.yml), so this file is
# never published.
#
# TWO PASSES (issue #306). While `site_live` is false coming-soon mode
# hides every section and every media page, so most content groups below have
# nothing to read on the committed build: a green run there said nothing about
# what launch would ship. So, after checking the committed build in `_site`,
# this script copies the tracked source files (`git ls-files`, so no ignored
# local content) into a temporary directory OUTSIDE the repo (no `.git`, so
# nothing run there can push), forces `site_live: true` in that copy only,
# adds the synthetic PDF entries in PDF_FIXTURES, builds it, and re-runs every
# assertion against that build with `--open-pass`. On that pass a group the
# mode would hide is a FAILURE, not a note. The copy and its build are deleted
# when the run ends, so nothing in them can be deployed, and the committed
# `_data/settings.yml` is never written (asserted below).
#
#   ruby scripts/verify-build-artifacts.rb --open-pass <source-copy> <its _site>
#
# is the internal re-entry the first pass uses; run the script bare.

require "fileutils"
require "rbconfig"
require "tmpdir"
require_relative "media_rules"
require_relative "../_plugins/media_order"
require_relative "person_rules"
require_relative "a11y_rules"
require_relative "../_plugins/weight_order"
require_relative "source_copy_rules"
require_relative "../_plugins/section_pages"
# After a11y_rules, which may put the bundle on the load path: a `require "json"` before it
# activates the default json gem, and `bundler/setup` then dies on the Gemfile.lock pin.
require "json"
require "cgi"

REPO_ROOT = File.expand_path("..", __dir__)
OPEN_PASS = ARGV[0] == "--open-pass"
ROOT = OPEN_PASS ? File.expand_path(ARGV.fetch(1)) : REPO_ROOT
SITE = OPEN_PASS ? File.expand_path(ARGV.fetch(2)) : File.join(REPO_ROOT, "_site")

# The archived-PDF suffix rule (issue #305): a lowercase `.pdf`, compared
# case-sensitively. This is the platform's rule end to end -- the shared
# `pdf_archive_file` field's `[.]pdf$` pattern and publish-opted-in-pdfs.sh's
# `^[A-Za-z0-9._-]+\.pdf$` both reject `report.PDF` -- so the layout (no
# `downcase`) and this script follow it rather than accepting any casing.
PDF_SUFFIX_RE = /\.pdf\z/

# The stricter rule the DEPLOY applies (cms-platform's
# scripts/publish-opted-in-pdfs.sh, at the tag in platform.lock): an opted-in
# `pdf_archive_file` is copied out of the private archive only when it matches
# `^[A-Za-z0-9._-]+\.pdf$` and contains no `..`; any other name aborts the
# deploy. The admin field's `[.]pdf$` is looser (it would accept `my file.pdf`
# or `a/b.pdf`), so THIS is where the stricter rule is enforced before deploy.
# `\A...\z`, not `^...$`: a name with a newline in it must not pass.
DEPLOY_PDF_KEY_RE = /\A[A-Za-z0-9._-]+\.pdf\z/

def deploy_accepts_pdf_key?(key)
  key.match?(DEPLOY_PDF_KEY_RE) && !key.include?("..")
end

# An entry's front matter parsed as the deploy script parses it (a real YAML
# parser, the same split and options), so "is this entry opted in" means the
# same thing here as at deploy time. Nil when there is none or it does not parse.
def media_front_matter(path)
  parts = File.read(path, encoding: "utf-8").split(/^---\s*$/, 3)
  return nil if parts.length < 3

  fm = YAML.safe_load(parts[1], aliases: true, permitted_classes: [Date, Time])
  fm.is_a?(Hash) ? fm : nil
rescue Psych::SyntaxError, Psych::DisallowedClass
  nil
end

# Synthetic `_media` entries the coming-soon-off pass adds to its disposable copy, so
# the withhold path, the publish path and the suffix rule all run even though
# no real entry is `pdf_public: true` today. [slug, pdf_archive_file,
# pdf_public]. Never written into the repo.
PDF_FIXTURE_PREFIX = "zz-verifier-fixture-"
PDF_FIXTURES = [
  ["#{PDF_FIXTURE_PREFIX}withheld", "verifier-fixture-withheld.pdf", false],
  ["#{PDF_FIXTURE_PREFIX}published", "verifier-fixture-published.pdf", true],
  ["#{PDF_FIXTURE_PREFIX}upper", "verifier-fixture-upper.PDF", true],
  ["#{PDF_FIXTURE_PREFIX}mixed", "verifier-fixture-mixed.Pdf", true],
  ["#{PDF_FIXTURE_PREFIX}no-suffix", "verifier-fixture-no-suffix", true],
  ["#{PDF_FIXTURE_PREFIX}pdf-txt", "verifier-fixture.pdf.txt", true],
].freeze
# `article_url` is optional. Two entries without one: with no PDF the home row is
# plain text; with a public PDF it still links to its own page (MediaRules.home_href).
NO_LINK_FIXTURES = [
  ["#{PDF_FIXTURE_PREFIX}no-link", nil, false],
  ["#{PDF_FIXTURE_PREFIX}no-link-pdf", "verifier-fixture-no-link.pdf", true],
].freeze

STATS = { executed: 0 }
failures = []
def check(failures, desc)
  STATS[:executed] += 1
  ok = yield
  puts(ok ? "  ok   #{desc}" : "  FAIL #{desc}")
  failures << desc unless ok
end

# A group whose content coming-soon mode hides. On the committed build
# that is expected while `site_live` is false, so it is announced, not failed.
# On the coming-soon-off pass coming-soon mode is forced off, so the same skip means the
# build does not render what launch would render: a failure.
def gate_hidden(failures, group)
  if OPEN_PASS
    check(failures, "#{group} ran against the coming-soon-off build") { false }
  else
    puts "  note #{group} did NOT run on this build (site_live is false, so the"
    puts "       content is hidden); the coming-soon-off pass below runs it."
  end
end

puts(OPEN_PASS ? "#### coming-soon-off pass: site_live forced on in a disposable copy" : "#### committed pass: _site")

# The coming-soon-off pass copies only what git tracks (copy_source_tree), so a
# file under a source folder that is not yet staged is in this `_site` but not
# in the copy's, and the two passes would check different sites. Stop first,
# naming the files, before either pass spends a build on them
# (scripts/source_copy_rules.rb).
unless OPEN_PASS
  untracked_sources = SourceCopyRules.untracked_source_files(REPO_ROOT) || []
  check(failures, "no untracked files under the site's source folders (the coming-soon-off copy takes only what git tracks)") do
    untracked_sources.empty?
  end
  unless untracked_sources.empty?
    puts SourceCopyRules.message(untracked_sources)
    exit 1
  end
end

# The site-verify reusable (platform-owned) runs only `jekyll build` and this script, so
# the unit tests for the rules this script applies run from here (issues #338, #339, #358, #360, and the copy-consistency checks).
# Committed pass only: the coming-soon-off re-entry would repeat them.
unless OPEN_PASS
  puts "== unit tests: scripts/test-media-rules.rb =="
  $stdout.flush
  unit_tests_passed = system(RbConfig.ruby, File.join(__dir__, "test-media-rules.rb"))
  check(failures, "scripts/test-media-rules.rb passes (output above)") { unit_tests_passed == true }

  puts "== unit tests: scripts/test-admin-config.rb =="
  $stdout.flush
  admin_config_passed = system(RbConfig.ruby, File.join(__dir__, "test-admin-config.rb"))
  check(failures, "scripts/test-admin-config.rb passes (output above)") { admin_config_passed == true }

  puts "== unit tests: scripts/test-person-rules.rb =="
  $stdout.flush
  person_rules_passed = system(RbConfig.ruby, File.join(__dir__, "test-person-rules.rb"))
  check(failures, "scripts/test-person-rules.rb passes (output above)") { person_rules_passed == true }

  puts "== unit tests: scripts/test-a11y-rules.rb =="
  $stdout.flush
  a11y_rules_passed = system(RbConfig.ruby, File.join(__dir__, "test-a11y-rules.rb"))
  check(failures, "scripts/test-a11y-rules.rb passes (output above)") { a11y_rules_passed == true }

  puts "== unit tests: scripts/test-site-meta.rb =="
  $stdout.flush
  site_meta_passed = system(RbConfig.ruby, File.join(__dir__, "test-site-meta.rb"))
  check(failures, "scripts/test-site-meta.rb passes (output above)") { site_meta_passed == true }

  puts "== unit tests: scripts/test-share-image.rb =="
  $stdout.flush
  share_image_passed = system(RbConfig.ruby, File.join(__dir__, "test-share-image.rb"))
  check(failures, "scripts/test-share-image.rb passes (output above)") { share_image_passed == true }

  puts "== unit tests: scripts/test-back-to-top-clearance.rb =="
  $stdout.flush
  back_to_top_passed = system(RbConfig.ruby, File.join(__dir__, "test-back-to-top-clearance.rb"))
  check(failures, "scripts/test-back-to-top-clearance.rb passes (output above)") { back_to_top_passed == true }

  puts "== unit tests: scripts/test-content-copy.rb =="
  $stdout.flush
  content_copy_passed = system(RbConfig.ruby, File.join(__dir__, "test-content-copy.rb"))
  check(failures, "scripts/test-content-copy.rb passes (output above)") { content_copy_passed == true }

  puts "== unit tests: scripts/test-event-media-polish.rb =="
  $stdout.flush
  event_media_polish_passed = system(RbConfig.ruby, File.join(__dir__, "test-event-media-polish.rb"))
  check(failures, "scripts/test-event-media-polish.rb passes (output above)") { event_media_polish_passed == true }

  puts "== unit tests: scripts/test-upcoming-events.mjs =="
  $stdout.flush
  upcoming_events_passed = system("node", "--test", File.join(__dir__, "test-upcoming-events.mjs"))
  check(failures, "scripts/test-upcoming-events.mjs passes (output above)") { upcoming_events_passed == true }

  puts "== unit tests: scripts/test-media-order.rb =="
  media_order_passed = system(RbConfig.ruby, File.join(__dir__, "test-media-order.rb"))
  check(failures, "scripts/test-media-order.rb passes (output above)") { media_order_passed == true }

  puts "== unit tests: scripts/test-section-pages.rb =="
  $stdout.flush
  # /work/, /career/, /built/ and /writing/ follow coming-soon mode (_plugins/section_pages.rb).
  section_pages_passed = system(RbConfig.ruby, File.join(__dir__, "test-section-pages.rb"))
  check(failures, "scripts/test-section-pages.rb passes (output above)") { section_pages_passed == true }

  puts "== unit tests: scripts/test-event-dates.rb =="
  $stdout.flush
  # Upcoming Events dates sort the same whether Decap saved them quoted or not.
  event_dates_passed = system(RbConfig.ruby, File.join(__dir__, "test-event-dates.rb"))
  check(failures, "scripts/test-event-dates.rb passes (output above)") { event_dates_passed == true }

  puts "== unit tests: scripts/test-photo-shape.rb =="
  $stdout.flush
  # The About photo's frame follows the uploaded file's shape (_plugins/photo_shape.rb).
  photo_shape_passed = system(RbConfig.ruby, File.join(__dir__, "test-photo-shape.rb"))
  check(failures, "scripts/test-photo-shape.rb passes (output above)") { photo_shape_passed == true }

  puts "== unit tests: scripts/test-inline-css.rb =="
  $stdout.flush
  inline_css_passed = system(RbConfig.ruby, File.join(__dir__, "test-inline-css.rb"))
  check(failures, "scripts/test-inline-css.rb passes (output above)") { inline_css_passed == true }

  puts "== unit tests: scripts/test-weight-order.rb =="
  $stdout.flush
  # The four weight-ordered sections build in a fixed order (_plugins/weight_order.rb).
  weight_order_passed = system(RbConfig.ruby, File.join(__dir__, "test-weight-order.rb"))
  check(failures, "scripts/test-weight-order.rb passes (output above)") { weight_order_passed == true }

  puts "== unit tests: scripts/test-source-copy-rules.rb =="
  $stdout.flush
  # The untracked-source check above (scripts/source_copy_rules.rb).
  source_copy_passed = system(RbConfig.ruby, File.join(__dir__, "test-source-copy-rules.rb"))
  check(failures, "scripts/test-source-copy-rules.rb passes (output above)") { source_copy_passed == true }

  # cms-platform#1179: /admin's position picker never saves a weight another
  # item in the section has, but a hand edit or an agent's commit can. The
  # layouts still build a fixed order (a tie goes to the file name), yet the
  # editor's list and the page would disagree about which comes first, so a
  # shared weight fails here, naming both files.
  puts "== Expertise, Experience, Accomplishments, Education: no two items share a position =="
  JodiWeightOrder.duplicates(File.expand_path("..", __dir__)).each do |folder, weight, a, b|
    check(failures, "#{folder}: #{a} and #{b} share weight #{format("%g", weight)}; give one of them its own place in /admin") { false }
  end
  check(failures, "every item in the four sections has its own weight") do
    JodiWeightOrder.duplicates(File.expand_path("..", __dir__)).empty?
  end
end

def read(path)
  # Pin every read to UTF-8 explicitly rather than depending on the ambient
  # locale. A bare `File.read` decodes with Encoding.default_external, which
  # Ruby derives from LANG/LC_ALL; this repo is UTF-8 but a hosted session's
  # ambient locale can be unset/"C", which resolves to US-ASCII and raises
  # `ArgumentError: invalid byte sequence in US-ASCII` on the first non-ASCII
  # byte (an em dash, curly quote, etc. — both `_media/*.md` copy and this
  # script's own source have them) before a single check runs. The platform
  # already hit and fixed this same class of bug twice (its Decap render hook
  # and its config renderer) — same fix here: pass `encoding:` explicitly so
  # decoding no longer depends on what the container happens to export.
  File.exist?(path) ? File.read(path, encoding: "utf-8") : nil
end

preview = File.join(SITE, "preview", "index.html")
notfound = File.join(SITE, "404.html")
logo = File.join(SITE, "assets", "images", "logo.svg")

puts "== #28 Live Preview + 404 =="
preview_html = read(preview)
check(failures, "_site/preview/index.html exists (admin Live Preview target)") { !preview_html.nil? }
check(failures, "/preview/ uses the gem preview shell (data-preview-root)") do
  preview_html&.include?("data-preview-root")
end
check(failures, "/preview/ is noindex,nofollow") do
  preview_html&.match?(/name="robots"\s+content="noindex,\s*nofollow"/)
end
# Guardrail: the preview surface must render NO bio content that coming-soon mode hides. The home
# layout's bio copy arrives at edit time via postMessage, never baked into
# the shell. Assert a few bio markers from mockup.html are absent.
%w[
  Wilson\ Sonsini
  Crowell\ &\ Moring
  nationally\ recognized\ leader
  digital\ health\ law
].each do |marker|
  check(failures, "/preview/ does NOT leak bio text coming-soon mode hides: #{marker.inspect}") do
    # Both spellings: the layouts print copy HTML-escaped (`&` as `&amp;`).
    preview_html && !preview_html.include?(marker) && !preview_html.include?(CGI.escapeHTML(marker))
  end
end

notfound_html = read(notfound)
check(failures, "_site/404.html exists (friendly not-found, not S3 NoSuchKey)") { !notfound_html.nil? }
check(failures, "404.html links back to / (home)") do
  notfound_html&.match?(%r{href="/?"})
end
# Scope the no-blog assertion to the 404 BODY (the page-content actions the
# site owns), NOT the gem's site-wide header nav — that "Blog" link is shared
# gem chrome present on every default-layout page (incl. /preview/), out of
# scope for #28. jodidaniel has no blog, so the 404 body must not add one.
notfound_body = notfound_html && notfound_html[/<main.*?<\/main>/m]
check(failures, "404.html body has NO /blog/ link (single-page bio, no blog)") do
  notfound_body && !notfound_body.include?("/blog/")
end
check(failures, "404.html is noindex,nofollow") do
  notfound_html&.match?(/name="robots"\s+content="noindex,\s*nofollow"/)
end
# 404 chrome must be generic, never marketing/bio copy.
check(failures, "404.html copy is generic chrome (says 'not found')") do
  notfound_html&.downcase&.include?("not found")
end

puts "== 404 page is the site's own, and the icon set is Jodi's =="
# The 404 used to take the cms-platform theme's `default` layout: dark, unrelated
# to this site, with an "RSS" link to a feed that has no entries.
check(failures, "404.html uses the site's own stylesheet (inlined), not the theme's main.css") do
  notfound_html&.match?(%r{<style>[^<]*\.not-found\{}) && !notfound_html.include?("/assets/css/main.css")
end
check(failures, "404.html advertises no feed (no RSS link, no alternate feed <link>)") do
  notfound_html && !notfound_html.include?("feed.xml") && !notfound_html.match?(/>\s*RSS\s*</) &&
    !notfound_html.include?("application/atom+xml")
end
# cms-platform's e2e/not-found.spec.js skips for this site (its 404 is not on the theme
# layout), so these are the checks that stand in for it: header, footer, a heading that
# says not found inside <main>, and a link home.
check(failures, "404.html has a site header, a site footer, and an h1 saying 'not found' inside <main>") do
  notfound_html&.match?(/class="site-header[ "]/) && notfound_html.match?(/<footer class="site-footer[ "]/) &&
    notfound_body&.match?(/<h1>[^<]*not found/i)
end
check(failures, "404.html has a skip link whose target is a focusable <main>") do
  target = notfound_html.to_s[/<a class="skip-link" href="#([^"]+)"/, 1]
  !target.nil? && notfound_html.match?(/<main id="#{Regexp.escape(target)}" tabindex="-1"/)
end
not_found_data = YAML.safe_load(read(File.join(ROOT, "_data", "not_found.yml")) || "") || {}
check(failures, "404.html copy comes from _data/not_found.yml (heading, message, button text, skip link)") do
  %w[heading message home_link_label skip_link_label].all? do |key|
    value = not_found_data[key].to_s
    # The layout prints each value with `| escape`, so look for the escaped form.
    !value.strip.empty? && notfound_html&.include?(CGI.escapeHTML(value))
  end
end
# The page is served for EVERY missing address, in coming-soon mode or not, so it must carry no
# bio copy, and its header must follow coming-soon mode like every other page's.
%w[Wilson\ Sonsini Crowell\ &\ Moring nationally\ recognized\ leader digital\ health\ law].each do |marker|
  check(failures, "404.html does NOT leak bio text: #{marker.inspect}") do
    notfound_html && !notfound_html.include?(marker) && !notfound_html.include?(CGI.escapeHTML(marker))
  end
end
gate_settings = YAML.safe_load(read(File.join(ROOT, "_data", "settings.yml")) || "") || {}
gate_tagline = if gate_settings["site_live"] == true
                 (YAML.safe_load(read(File.join(ROOT, "_data", "header.yml")) || "") || {})["tagline"].to_s
               else
                 gate_settings.dig("coming_soon", "tagline").to_s
               end
check(failures, "404.html header tagline follows coming-soon mode (#{gate_tagline.inspect})") do
  gate_tagline.empty? ? !notfound_html.to_s.include?('class="tagline"') : notfound_html.to_s.include?(">#{CGI.escapeHTML(gate_tagline)}<")
end

# PNG width/height from the IHDR chunk; nil when the bytes are not a PNG.
def png_size(bytes)
  return nil unless bytes && bytes.byteslice(0, 8) == "\x89PNG\r\n\x1a\n".b && bytes.byteslice(12, 4) == "IHDR"

  bytes.byteslice(16, 8).unpack("NN")
end

def site_bytes(rel)
  path = File.join(SITE, rel)
  File.exist?(path) ? File.binread(path) : nil
end

{ "favicon-32x32.png" => [32, 32], "apple-touch-icon.png" => [180, 180] }.each do |rel, size|
  check(failures, "/#{rel} is a #{size.join('x')} PNG") { png_size(site_bytes(rel)) == size }
end
ico = site_bytes("favicon.ico")
ico_sizes =
  if ico && ico.bytesize >= 6 && ico.unpack("vvv") == [0, 1, ico.unpack("vvv")[2]]
    (0...ico.unpack("vvv")[2]).map do |i|
      w, h, _c, _r, _planes, _bpp, len, off = ico.byteslice(6 + 16 * i, 16).unpack("CCCCvvVV")
      png_size(ico.byteslice(off, len)) == [w, h] ? w : nil
    end
  else
    []
  end
check(failures, "/favicon.ico is an ICO of PNG images that includes 16 and 32 px (got #{ico_sizes.inspect})") do
  ico_sizes.all? && ([16, 32] - ico_sizes).empty?
end
favicon_svg = read(File.join(SITE, "assets", "favicon.svg"))
# Jodi chose monogram option 8, "Navy to steel gradient": a #2d5a7b to #1a3a5c
# gradient tile (id g8) under two #5dd9e8 strokes of width 6.5 that draw the J and D.
check(failures, "/assets/favicon.svg is Jodi's chosen JD monogram (navy-to-steel gradient tile, cyan strokes), not the theme placeholder") do
  favicon_svg&.include?('<linearGradient id="g8"') &&
    favicon_svg.include?('stop-color="#2d5a7b"') && favicon_svg.include?('stop-color="#1a3a5c"') &&
    favicon_svg.include?('fill="url(#g8)"') &&
    favicon_svg.scan('stroke="#5dd9e8"').size == 2 && favicon_svg.include?('stroke-width="6.5"')
end
# The theme's favicon.html include (cms-platform v0.1.197+) emits the .ico and
# Apple touch icon links only because the site ships /favicon.ico and
# /apple-touch-icon.png at its root; these built pages are the only guard on that.
media_page = Dir.glob(File.join(SITE, "media", "*", "index.html")).min
check(failures, "_site has at least one /media/<slug>/ page to check the icon links on") { !media_page.nil? }
icon_pages = [["/", "index.html"], ["/404.html", "404.html"]]
icon_pages << ["/media/#{File.basename(File.dirname(media_page))}/", media_page.delete_prefix("#{SITE}/")] if media_page
icon_pages.each do |label, rel|
  html = read(File.join(SITE, rel))
  check(failures, "#{label} <head> links favicon.ico, the SVG icon and the Apple touch icon") do
    html&.match?(%r{<link rel="icon" href="/favicon\.ico"}) &&
      html.match?(%r{<link rel="icon" type="image/svg\+xml" href="/assets/favicon\.svg"}) &&
      html.match?(%r{<link rel="apple-touch-icon" href="/apple-touch-icon\.png"})
  end
end

puts "== #31 Jodi's logo (no 'AD' leak) =="
logo_svg = read(logo)
check(failures, "_site/assets/images/logo.svg exists (site file shadows the gem)") { !logo_svg.nil? }
check(failures, "logo is Jodi's 'JD' mark") { logo_svg&.include?(">JD<") }
check(failures, "logo is NOT the gem's 'AD' (Adam Daniel) mark") do
  logo_svg && !logo_svg.include?(">AD<")
end
# The rendered admin config must resolve logo_url to the site's own asset.
admin_cfg = read(File.join(SITE, "admin", "config.yml"))
check(failures, "admin config.yml logo_url -> <site>/assets/images/logo.svg") do
  admin_cfg&.include?("logo_url: https://jodidaniel.com/assets/images/logo.svg")
end

puts "== media items resolve (no 404) =="
# Regression guard for the bug where EVERY media link 404'd.
#
# _layouts/home.html links each media item with {{ item.url }}. For a Jekyll
# collection document `url` is the document's OWN address — Jekyll's
# DocumentDrop defines `url`, which shadows any front-matter `url:` key — so
# that link can only ever be /media/<slug>/. While the collection was
# `output: false` that address was never written and all 15 links 404'd
# (proven on preview-pr176 before the fix). The outbound article link now
# lives in `article_url`, and each item renders a real page.
# Drafts (`published: false`, the Hidden switch on in /admin) are dropped
# from `site.media` by Jekyll, so every built-output check below runs over the
# published entries only. The drafts get their own block right after: their
# source rules still hold, and they must NOT reach the built site.
media_src_all = Dir[File.join(ROOT, "_media", "*.md")].sort
media_drafts = media_src_all.select { |src| media_front_matter(src)&.fetch("published", true) == false }
# The platform's publish test puts a throw-away item here for a few minutes
# (cms-platform#1367). The site must build with it and list it nowhere, so the
# checks over real entries leave it out.
media_tests = (media_src_all - media_drafts).select { |src| MediaRules.publish_test_item?(src, media_front_matter(src)) }
media_src = media_src_all - media_drafts - media_tests
check(failures, "_media/ has entries to check") { !media_src.empty? }

media_tests.each do |src|
  slug = File.basename(src, ".md")
  check(failures, "publish test item _media/#{slug}.md is not on the home page") do
    home = read(File.join(SITE, "index.html")).to_s
    !home.empty? && MediaRules.row_index(home, src, media_front_matter(src)).nil? && !home.include?(slug)
  end
  check(failures, "publish test item _media/#{slug}.md is not on /writing/") do
    writing = read(File.join(SITE, "writing", "index.html")).to_s
    !writing.empty? && MediaRules.row_index(writing, src, media_front_matter(src)).nil? && !writing.include?(slug)
  end
end

media_drafts.each do |src|
  slug = File.basename(src, ".md")
  fm = media_front_matter(src) || {}
  check(failures, "draft _media/#{slug}.md has no built page") do
    !File.exist?(MediaRules.page_path(SITE, src, fm))
  end
  # `article_url` is optional (a blank field writes no key), so only the
  # shadowed `url:` is refused.
  check(failures, "draft _media/#{slug}.md does not use the shadowed `url:` (the link is `article_url:`)") do
    !fm.key?("url")
  end
  check(failures, "draft _media/#{slug}.md date_display is Month YYYY, a bare year, or \"Ongoing\"") do
    MediaRules.date_display_problem(fm).nil?
  end
  check(failures, "draft _media/#{slug}.md source carries no 4-digit year") do
    !MediaRules.optional_text(fm, "source").match?(/\b\d{4}\b/)
  end
end

media_src.each do |src|
  slug = File.basename(src, ".md")
  fm = read(src)
  # The trap that caused the outage: a front-matter `url:` is unreachable from
  # Liquid. Decap writes whatever admin/collections.site.yml names, so this
  # also catches the seam regressing to `url`.
  # `article_url:` itself is optional: a blank one renders the row as plain text.
  check(failures, "_media/#{slug}.md does not use the shadowed `url:` (the link is `article_url:`)") do
    !fm.match?(/^url:/)
  end
  # Jekyll builds `/media/:slug/` from its OWN slug of the file name, which drops
  # characters such as an em dash (issue #339), so the address is not the raw name.
  check(failures, "/media/#{MediaRules.page_slug(src, media_front_matter(src))}/ is a real page (home page links here)") do
    File.exist?(MediaRules.page_path(SITE, src, media_front_matter(src)))
  end
end

puts "== media date_display: a real date field, not baked into source =="
# Jodi's second ask: month + year on each media item. The date used to live
# inside `source` strings ("Bloomberg Law, 2018"), which is why the "no
# 4-digit year in source" check below exists -- once date_display renders
# beside source (_layouts/home.html, _layouts/media.html), a leftover year
# still in source would render the date TWICE. Parsed with the `yaml` stdlib
# (AGENTS.md), never a regex/line-scan over front matter.
#
# `date_display` is optional: absent, empty, a bare year, or "Ongoing" are all real,
# deliberately-incomplete content states pending the owner filling them in from
# /admin, not build failures. Absent counts the same as empty because Decap writes
# NO key for an optional text field left blank (issue #338). See docs/CONTENT-MODEL.md.
undated_media = []
media_src.each do |src|
  slug = File.basename(src, ".md")
  # The date picker saves `sort_date` unquoted, which YAML reads as a Date,
  # so the parse permits Date (media_front_matter).
  fm = media_front_matter(src) || {}

  date_display = MediaRules.optional_text(fm, "date_display")
  unless date_display.empty?
    check(
      failures,
      "_media/#{slug}.md date_display #{date_display.inspect} is Month YYYY, a bare year, or \"Ongoing\""
    ) { MediaRules.date_display_problem(fm).nil? }
  end

  source = fm["source"].to_s
  check(failures, "_media/#{slug}.md source #{source.inspect} carries no 4-digit year (date lives in date_display)") do
    !source.match?(/\d{4}/)
  end

  # No date = listed last. "Ongoing" is a deliberate final answer
  # (2-data-advisor-blog.md's ongoing blog, listed first in its category),
  # not a gap waiting on the owner, so it is NOT flagged here.
  undated_media << slug if MediaRules.sort_date(fm).nil? && date_display != "Ongoing"
end

if undated_media.empty?
  puts "  ok   every media item has a date (or is \"Ongoing\")"
else
  puts "  note #{undated_media.length} media item(s) have no date, so they are listed last in their " \
       "category -- not a failure, closes itself when the owner picks a date in /admin:"
  undated_media.sort.each { |slug| puts "       - #{slug}" }
end

puts "== media order: the date decides, not a typed number (cms-platform#1178) =="
# Every item, drafts included: `sort_date` is blank or a real day, written as
# "YYYY-MM-DD" (the search and hand edits quote it; the date picker saves it
# unquoted, which YAML reads as a Date -- both mean the same day, and
# _plugins/media_order.rb accepts both). No item carries the retired `weight`.
media_src_all.each do |src|
  slug = File.basename(src, ".md")
  fm = media_front_matter(src) || {}
  check(failures, "_media/#{slug}.md sort_date #{fm["sort_date"].inspect} is blank or a real YYYY-MM-DD date") do
    MediaRules.sort_date_problem(fm).nil?
  end
  check(failures, "_media/#{slug}.md has no `weight` (the date orders media now)") { !fm.key?("weight") }
end

puts "== issue #196: About nav anchors must resolve to a real section id =="
# `admin/collections.site.yml` turned `anchor` from a free-text string into a
# `select` over the destination sections, which stops a NEW typo through the
# UI. It does NOT catch a bad anchor already committed, one introduced by a
# direct file edit, or a section id renamed in _layouts/home.html while
# _data/about.yml still names the old one -- the more likely real-world
# break. So this asserts the BUILT artifact, not the source: for every entry
# in _data/about.yml's `nav`, the built home page must contain a real
# `<section id="...">` matching that entry's `anchor`. Parsed with the `yaml`
# stdlib (AGENTS.md) -- never a regex/line-scan over the data file.
about_yaml = YAML.safe_load(read(File.join(ROOT, "_data", "about.yml")) || "") || {}
nav_entries = about_yaml["nav"].to_a
check(failures, "_data/about.yml has nav entries to check (issue #196)") { !nav_entries.empty? }

home_html_for_nav = read(File.join(SITE, "index.html"))
built_section_ids = home_html_for_nav.to_s.scan(/<section\s+id="([a-z-]+)"/).flatten

if built_section_ids.empty?
  # Vacuous while site_live is false: coming-soon mode (_layouts/home.html) hides
  # every section, so the built page has nothing to check anchors against.
  # Same posture as the PDF-checks note below -- say so rather than let a
  # pass here imply coverage it doesn't have.
  gate_hidden(failures, "the issue #196 nav-anchor id checks")
else
  # Jekyll drops `published: false` documents, so this is what the layout's
  # site.events holds.
  shown_events = Dir[File.join(ROOT, "_events", "*.md")].reject do |src|
    fm = (read(src) || "")[/\A---\s*\n(.*?)\n---/m, 1]
    data = fm && (YAML.safe_load(fm, permitted_classes: [Date]) rescue nil)
    data.is_a?(Hash) && data["published"] == false
  end
  nav_entries.each do |entry|
    anchor = entry.is_a?(Hash) ? entry["anchor"].to_s : ""
    label = entry.is_a?(Hash) ? entry["label"].to_s : ""
    if anchor == "events" && shown_events.empty?
      check(failures, "with no events, the built page has no #{label.inspect} nav link (anchor \"events\")") do
        !home_html_for_nav.include?('href="#events"')
      end
      next
    end
    check(
      failures,
      "About nav entry #{label.inspect} (anchor #{anchor.inspect}) resolves to a built " \
      "section id -- valid ids: #{built_section_ids.sort.inspect}"
    ) { built_section_ids.include?(anchor) }
  end
end

puts "== media nav label matches the section heading =="
# label and settings.section_headings.media_heading are separate strings by
# design (a nav label may be shorter than a headline) but must name the SAME
# thing -- "Media" described a category that no longer exists now that the
# section is split into what she wrote and what was written about her.
# Scoped to the `media` entry only: the other six nav labels are deliberately
# short forms of their headings ("Expertise" vs "What Jodi Works On") and
# that's fine -- this check must not catch them. Reuses `about_yaml` /
# `nav_entries`, already parsed with the `yaml` stdlib above; runs
# unconditionally (unlike the anchor checks above) since it compares two
# data files, not the built page.
settings_yaml_for_nav_label = YAML.safe_load(read(File.join(ROOT, "_data", "settings.yml")) || "") || {}
media_heading = settings_yaml_for_nav_label.dig("section_headings", "media_heading").to_s
media_nav_entry = nav_entries.find { |e| e.is_a?(Hash) && e["anchor"] == "media" }
media_nav_label = media_nav_entry.is_a?(Hash) ? media_nav_entry["label"].to_s : nil
check(
  failures,
  "_data/about.yml media nav label #{media_nav_label.inspect} == " \
  "settings.section_headings.media_heading #{media_heading.inspect}"
) { !media_nav_entry.nil? && media_nav_label == media_heading }

puts "== issues #194 / #195: rendered admin fields (link_label, pdf_label, .pdf pattern) =="
# Parsed with the `yaml` stdlib, never a regex/line-scan (AGENTS.md) — a regex
# over this flow-mapping seam can't tell `pattern:` apart from `hint:` text
# that happens to mention "pdf", and it can't see a field that moved lines.
seam_text = read(File.join(ROOT, "admin", "collections.site.yml"))
seam_yaml = seam_text && YAML.safe_load(seam_text)
media_seam = seam_yaml.is_a?(Array) ? seam_yaml.find { |c| c.is_a?(Hash) && c["name"] == "media" } : nil
check(failures, "admin seam parses as YAML and has a `media` collection") { !media_seam.nil? }
media_seam_fields = (media_seam && media_seam["fields"]).to_a.each_with_object({}) do |f, h|
  h[f["name"]] = f if f.is_a?(Hash)
end

# cms-platform#1178: the date orders media; there is no number to keep unique.
check(failures, "admin seam's media editor has a Date picker and no order number") do
  f = media_seam_fields["sort_date"]
  !f.nil? && f["widget"] == "datetime" && f["time_format"] == false && f["format"] == "YYYY-MM-DD" &&
    !media_seam_fields.key?("weight")
end

# Shared platform fields are `$ref` nodes in the site-owned seam, so their
# actual Decap contract exists only in the rendered config. Read the build
# artifact the editor receives; continuing to inspect only the raw seam would
# mistake every shared field for a missing field.
admin_config = admin_cfg && YAML.safe_load(
  admin_cfg,
  permitted_classes: [Date],
  aliases: true
)
media_admin = admin_config.is_a?(Hash) ? admin_config.fetch("collections", []).find do |collection|
  collection.is_a?(Hash) && collection["name"] == "media"
end : nil
check(failures, "rendered admin config parses as YAML and has a `media` collection") { !media_admin.nil? }
media_admin_fields = (media_admin && media_admin["fields"]).to_a.each_with_object({}) do |field, fields|
  fields[field["name"]] = field if field.is_a?(Hash)
end

# The PDF BYTES must never enter this repo. jodidaniel.com is PUBLIC, so a
# committed PDF of a third-party article is world-readable at
# raw.githubusercontent.com regardless of what the site renders — and git
# history is immutable, so a later `git rm` does not take it back. The archive
# is private S3; the seam names an OBJECT in it. A `file`/`image` widget here
# would quietly restore the repo-upload path, so assert its absence, not just
# the new field's presence. See docs/CONTENT-MODEL.md, "Archived PDFs".
pdf_field = media_admin_fields["pdf_archive_file"]
check(failures, "rendered admin config names the archived PDF and offers NO repo upload") do
  pdf_field && pdf_field["widget"] == "string" && media_admin_fields["pdf"].nil?
end
# The field's own suffix rule, compiled once: the check below proves it is the
# case-sensitive rule (issue #305), and the per-entry loop further down holds
# every real entry's `pdf_archive_file` to it, so a hand edit that Decap never
# validated cannot slip a `.PDF` name past the editor's rule.
field_suffix_rule = begin
  pattern = pdf_field && pdf_field["pattern"]
  if pattern.is_a?(Array) && pattern.length == 2 && pattern[0].is_a?(String) && !pattern[1].to_s.empty?
    Regexp.new(pattern[0])
  end
rescue RegexpError
  nil
end
check(failures, "rendered `pdf_archive_file` validates a lowercase `.pdf` suffix, case-sensitively (issues #195, #305)") do
  suffix = field_suffix_rule
  !suffix.nil? &&
    suffix.match?("report.pdf") &&
    !suffix.match?("report.txt") &&
    !suffix.match?("reportxpdf") &&
    !suffix.match?("report.pdf.txt") &&
    !suffix.match?("report.PDF") &&
    !suffix.match?("report.Pdf") &&
    !suffix.match?("report")
end
check(failures, "rendered admin config offers the `pdf_public` gate, defaulting to OFF") do
  f = media_admin_fields["pdf_public"]
  !f.nil? && f["widget"] == "boolean" && f["default"] == false
end

check(failures, "admin seam offers `link_label` on media entries, and it's optional (issue #194)") do
  f = media_seam_fields["link_label"]
  !f.nil? && f["required"] == false
end
check(failures, "rendered admin config offers `pdf_label` on media entries, and it's optional (issue #194)") do
  f = media_admin_fields["pdf_label"]
  !f.nil? && f["required"] == false
end
check(failures, "admin seam offers `date_display` on media entries, and it's optional") do
  f = media_seam_fields["date_display"]
  !f.nil? && f["required"] == false
end

# Issue #359: the fade-in is skipped when a media item anchor is the target, so the
# item you return to is not washed out. Runs in both coming-soon states (the CSS ships either way).
check(failures, "jodidaniel.css skips the fade-in when a media item is the :target (issue #359)") do
  css = read(File.join(SITE, "assets", "css", "jodidaniel.css")).to_s
  css.match?(/body:has\(\.media-list li:target\)\s+\.animate-in\s*\{[^}]*animation:\s*none/)
end

# Drafts stay off the page. Meaningful on the coming-soon-off pass, where the
# home page renders every section; on the committed pass it holds trivially.
# A hidden media item is found by its row id, not its title: two of her talks can
# share a title, and showing one must not read as the hidden other one leaking.
home_for_drafts = read(File.join(SITE, "index.html")).to_s
# /writing/ lists every item, so a draft would show there first.
writing_for_drafts = read(File.join(SITE, "writing", "index.html")).to_s
media_drafts.each do |src|
  fm = media_front_matter(src) || {}
  check(failures, "home page does not show the draft _media/#{File.basename(src)}") do
    !MediaRules.row_rendered?(home_for_drafts, src, fm)
  end
  check(failures, "/writing/ does not show the draft _media/#{File.basename(src)}") do
    !MediaRules.row_rendered?(writing_for_drafts, src, fm)
  end
end
draft_titles = Dir[File.join(ROOT, "_accomplishments", "*.md")].filter_map do |src|
  fm = media_front_matter(src)
  fm["title"].to_s if fm && fm["published"] == false
end
built_for_drafts = read(File.join(SITE, "built", "index.html")).to_s
draft_titles.reject(&:empty?).each do |title|
  check(failures, "home page does not show the draft #{title.inspect}") do
    !MediaRules.title_rendered?(home_for_drafts, title)
  end
  check(failures, "/built/ does not show the draft #{title.inspect}") do
    !MediaRules.title_rendered?(built_for_drafts, title)
  end
end

# Every media link the home page and /writing/ actually render must resolve to a
# built file. Vacuous while site_live is false (coming-soon mode hides both lists) —
# the per-item page assertions above cover both coming-soon states. The home page
# shows only the newest few per category, so every row is checked on /writing/,
# which lists them all with the same row markup (_includes/media-row.html).
home_html = read(File.join(SITE, "index.html"))
writing_html = read(File.join(SITE, "writing", "index.html"))
home_media_links = (home_html.to_s + writing_html.to_s).scan(%r{href="(/media/[^"]*)"}).flatten.uniq
if OPEN_PASS
  # A row links out to its article_url and keeps /media/<slug>/ only for an item
  # with a public PDF (MediaRules.home_href); the fixtures include one.
  check(failures, "built /writing/ links a public-PDF item to its media page") { writing_html.to_s.include?('href="/media/') }
  media_src.each do |src|
    fm = media_front_matter(src) || {}
    href = MediaRules.home_href(src, fm)
    if href
      check(failures, "/writing/ row for _media/#{File.basename(src)} links to #{href}") do
        writing_html.to_s.include?(%(href="#{CGI.escapeHTML(href)}"))
      end
    else
      # No article and no public PDF: the row is plain text. Read the row's own
      # <li> (ids are unique) and require no link in it at all.
      row_id = %(id="media-#{MediaRules.page_slug(src, fm)}")
      row = writing_html.to_s[/<li #{Regexp.escape(row_id)}[^>]*>.*?<\/li>/m]
      check(failures, "/writing/ row for _media/#{File.basename(src)} (no article, no public PDF) is plain text, not a link") do
        !row.nil? && !row.include?("<a ") && row.include?(%(class="m-row"))
      end
    end
  end
  check(failures, "a no-link media row ran (#{NO_LINK_FIXTURES.size} fixtures)") do
    media_src.any? { |src| MediaRules.home_href(src, media_front_matter(src) || {}).nil? }
  end
end
home_media_links.each do |href|
  check(failures, "home page or /writing/ link #{href} resolves in _site") do
    File.exist?(File.join(SITE, href.sub(%r{\A/}, ""), "index.html"))
  end
end

# cms-platform#1178: each category is listed newest date first, undated last,
# ties by file name -- the order _plugins/media_order.rb promises, read back
# from the built page (each item's row id, in page order). On the coming-soon-off
# pass the verifier's PDF fixtures share one date, so this also pins that
# items with the same date come out in file-name order.
if OPEN_PASS
  media_src.map { |src| [File.basename(src), media_front_matter(src) || {}, src] }
           .group_by { |_, fm, _| fm["category"] }.each do |category, items|
    # Each item's row id, which is unique even where two rows link to the same URL.
    expected = JodiMediaOrder.order(items).map { |_, fm, src| %(id="media-#{MediaRules.page_slug(src, fm)}") }
    found = expected.select { |id| writing_html.to_s.include?(id) }
                    .sort_by { |id| writing_html.to_s.index(id) }
    check(failures, "#{category}: built /writing/ lists items newest date first, undated last, ties by file name " \
                    "-- found #{found.inspect}, expected #{expected.inspect}") { found == expected }
  end
end

# Each built item page must carry its outbound article link, and the PDF link
# whenever the entry has one.
#
# The article-link SVG (globe icon, path starts "M11.99 2C6.47 2 2 6.48…") and
# the PDF-link SVG (document icon, path starts "M19 3H5c-1.1…") are each
# used exactly once in _layouts/media.html, so the text immediately after
# either one's closing </svg> and before the closing </a> IS that button's
# rendered label — this is how the two checks below read the label Liquid
# actually chose, from the built HTML, rather than re-deriving it in Ruby and
# risking the two maps drifting apart while still agreeing with each other.
ARTICLE_LABEL_RE = /M11\.99 2C6\.47 2 2 6\.48 2 12s4\.47.*?<\/svg>\s*([^<]+?)\s*<\/a>/m
PDF_HREF_RE = /href="([^"]+)"[^>]*>\s*<svg[^>]*><path d="M19 3H5c-1\.1/m
pdf_public_checks = 0
pdf_gated_checks = 0
pdf_refused_checks = 0
article_labels = {} # slug => rendered label text, pages with coming-soon mode off only
media_src.each do |src|
  slug = File.basename(src, ".md")
  src_fm = read(src)
  article = src_fm[/^article_url:\s*"?([^"\n]+)"?/, 1].to_s.strip
  pdf_key = src_fm[/^pdf_archive_file:\s*"?([^"\n]+?)"?\s*$/, 1].to_s.strip
  # Only a literal `true` turns coming-soon mode off; anything else (absent, false,
  # "false", empty) keeps it shut — mirrors the layout's `== true` test.
  pdf_public = src_fm[/^pdf_public:\s*(\S+)\s*$/, 1].to_s.strip == "true"
  # Issue #305: every real entry's archive name obeys the field's own rule.
  # Decap applies it only to saves made in /admin; this catches a hand edit.
  # Committed pass only: the coming-soon-off copy adds fixtures that break the rule
  # on purpose, and its real entries are the same files checked here.
  if !OPEN_PASS && !pdf_key.empty?
    check(failures, "_media/#{slug}.md pdf_archive_file #{pdf_key.inspect} ends in a lowercase .pdf (the field's rule)") do
      !field_suffix_rule.nil? && field_suffix_rule.match?(pdf_key)
    end
  end
  # Item 1 of the review round on issue #306: the PDF's bytes live in a private
  # archive CI cannot read, so whether the object EXISTS is the deploy's check
  # (it fails loudly). What CI can verify is the name: the deploy refuses any
  # opted-in name outside `[A-Za-z0-9._-]+.pdf`, and the admin field is looser,
  # so a ticked box over such a name would pass the editor and fail the deploy.
  # Committed pass only (the coming-soon-off copy's fixtures break the rule on
  # purpose); it runs whatever the coming-soon state, since it reads the source.
  if !OPEN_PASS && (front = media_front_matter(src)) && front["pdf_public"] == true
    opted_key = front["pdf_archive_file"].to_s.strip
    check(failures, "_media/#{slug}.md publishes its PDF under a name the deploy accepts (#{opted_key.inspect})") do
      deploy_accepts_pdf_key?(opted_key)
    end
    unless deploy_accepts_pdf_key?(opted_key)
      puts "       ^ _media/#{slug}.md has \"Publish this PDF\" ticked, but its archived file name"
      puts "         #{opted_key.inspect} cannot be published. The name must use only letters, numbers,"
      puts "         dots, dashes and underscores (no spaces, no slashes, no \"..\"), and end in a"
      puts "         lowercase .pdf. Rename the file in the private archive to match and update"
      puts "         the \"Archived PDF\" field, or untick \"Publish this PDF\"."
    end
  end
  page = read(MediaRules.page_path(SITE, src, media_front_matter(src)))
  next if page.nil?
  gated = page.include?("noindex,nofollow")
  if OPEN_PASS
    check(failures, "/media/#{slug}/ renders its full page, not the coming-soon shell") { !gated }
  end
  if gated
    # Coming-soon mode on: the item page must be the coming-soon shell only.
    check(failures, "/media/#{slug}/ leaks no bio content in coming-soon mode") do
      # The stylesheet is inlined (_plugins/inline_css.rb), and it names `.section-title`
      # as a selector, so look at the page without its <style> elements.
      markup = page.gsub(%r{<style\b[^>]*>.*?</style>}m, "")
      (article.empty? || (!markup.include?(article) && !markup.include?(CGI.escapeHTML(article)))) &&
        !markup.include?("section-title")
    end
  else
    if article.empty?
      # A blank `article_url` (optional) must not leave an empty outbound button.
      check(failures, "/media/#{slug}/ shows no outbound button (no article_url)") do
        page[ARTICLE_LABEL_RE, 1].nil?
      end
    else
      check(failures, "/media/#{slug}/ links out to its article_url") do
        # Printed with `| escape`, so a URL's `&` arrives as `&amp;`.
        page.include?(CGI.escapeHTML(article))
      end
    end
    # Issue #359: the back link returns to THIS item's row, not the top of the
    # list. Every row is on /writing/, which must carry the matching element id.
    page_slug = MediaRules.page_slug(src, media_front_matter(src))
    check(failures, "/media/#{slug}/ back link targets its own item on /writing/ (/writing/#media-#{page_slug})") do
      page.match?(%r{media-detail__back">\s*<a href="/writing/#media-#{Regexp.escape(page_slug)}">})
    end
    check(failures, "/writing/ has id=\"media-#{page_slug}\" for /media/#{slug}/'s back link") do
      writing_html.to_s.include?(%(id="media-#{page_slug}"))
    end
    label = page[ARTICLE_LABEL_RE, 1]
    article_labels[slug] = label unless article.empty?
    unless pdf_key.empty?
      if pdf_public && pdf_key.match?(PDF_SUFFIX_RE)
        pdf_public_checks += 1
        href = "/media-pdfs/#{pdf_key}"
        check(failures, "/media/#{slug}/ links to its published PDF (#{href})") do
          page.include?(href)
        end
        # Issue #195, belt half: coming-soon mode is off, so the layout's has_pdf
        # guard let the button through — and the href it RENDERED (not just the
        # front-matter string) must still end in `.pdf`. This catches the guard
        # regressing even if the seam pattern still blocks new saves.
        check(failures, "/media/#{slug}/'s rendered PDF href ends in a lowercase .pdf") do
          h = page[PDF_HREF_RE, 1]
          !h.nil? && h.match?(PDF_SUFFIX_RE)
        end
        # Ticking the box renders a download button; if nothing put the file
        # under _site/media-pdfs/ the button is a confident 404. The publish
        # step that copies an opted-in object out of the private archive is
        # platform-side (cms-platform), so until a site's deploy runs it this
        # assertion is what stops the box being ticked into a broken link
        # rather than a working download.
        #
        # A name the deploy would refuse is not staged and is reported, with the
        # reason, by the committed pass's name check; failing "exists" for it
        # too would only say the same thing less usefully.
        if deploy_accepts_pdf_key?(pdf_key)
          check(failures, "published PDF #{href} exists in _site") do
            File.exist?(File.join(SITE, "media-pdfs", pdf_key))
          end
        end
      elsif pdf_public
        pdf_refused_checks += 1
        # Issue #305: the box is ticked but the name is not a lowercase `.pdf`.
        # The field rejects that name at save time and the deploy refuses to
        # copy it out of the archive, so the layout must not offer a download
        # either: a button here would link to a file that is never published.
        check(failures, "/media/#{slug}/ shows no PDF button for #{pdf_key.inspect} (not a lowercase .pdf name)") do
          !page.include?("/media-pdfs/") && page[PDF_HREF_RE, 1].nil?
        end
      else
        pdf_gated_checks += 1
        # THE assertion this feature turns on. An archived PDF that has not
        # been cleared for republication must leave NO trace on the public
        # page: no button, no href, and not even the file name in a comment or
        # a JSON-LD blob. Asserting only "no button" would pass a page that
        # still leaked a guessable URL, which is the failure this gate exists
        # to prevent.
        check(failures, "/media/#{slug}/ withholds its ungated PDF (#{pdf_key})") do
          !page.include?("/media-pdfs/") && !page.include?(pdf_key) &&
            page[PDF_HREF_RE, 1].nil?
        end
      end
    end
  end
end

# Issue #194 regression guard: before the fix, EVERY item said "Read the
# article" regardless of category — a podcast, a Supreme Court brief PDF, and
# a conference talk all rendered the same wrong verb. Assert the category
# default actually reached the built HTML, not just the layout source: at
# least one non-default label must appear, and (since the catalogue carries
# at least one `Podcasts & Interviews` and one `Briefs, Testimony & Reports`
# entry — see _media/1-ai-health-care-hipaa.md and _media/1-fda-amicus.md) at
# least two DISTINCT labels must appear across the built pages with coming-soon mode off.
distinct_labels = article_labels.values.compact.uniq
# ...and "with coming-soon mode off" in that sentence is load-bearing, which is why these two are
# guarded rather than asserted flat. A media item's whole <article> -- the
# outbound-link button included -- sits inside `{% if live %}`, so a build in COMING-SOON MODE
# renders zero labels and both checks below fail for a reason that is not a
# defect. Coming-soon mode is the normal state of this site until the copy sign-off (issue
# #26), so left unguarded they made a clean tree report failure on every run,
# which is the fastest way to teach someone to stop reading this script's
# output. Announce the vacuity instead -- the same contract the PDF and
# nav-anchor groups follow below and above.
if article_labels.empty?
  gate_hidden(failures, "the issue #194 outbound-link label checks")
else
  check(failures, "built media pages render more than one outbound-link label (issue #194)") do
    distinct_labels.length >= 2
  end
  check(failures, "built media pages do NOT all say \"Read the article\" (issue #194)") do
    distinct_labels != ["Read the article"]
  end
end

# The PDF assertions above are CONDITIONAL on an entry carrying a
# `pdf_archive_file`, and they split two ways. Say which half actually ran:
# "All build-artifact assertions passed" over zero of either is the green light
# wired to nothing that AGENTS.md warns about. Neither zero is a FAILURE — a
# catalogue with no archived PDFs, or none yet cleared for republication, are
# both legitimate content states — but the coverage claim has to be honest.
# Two DIFFERENT reasons these can be zero, and saying the wrong one is worse
# than saying nothing: "no entry carries a key" is a content statement, and
# while coming-soon mode is on it is simply false — every media page is a
# coming-soon shell, so there is no rendered page for either assertion to read.
# Count the keys in the SOURCE, independently of coming-soon mode, so the note names the
# real reason.
keys_in_content = media_src.count { |f| read(f).to_s =~ /^pdf_archive_file:\s*\S/ }
if OPEN_PASS
  # The coming-soon-off copy carries PDF_FIXTURES, so all three paths must run here;
  # a zero means the fixtures or the forced-off mode did not reach the built pages.
  check(failures, "PDF withhold assertion ran (#{pdf_gated_checks} entries)") { pdf_gated_checks.positive? }
  check(failures, "PDF publish assertion ran (#{pdf_public_checks} entries)") { pdf_public_checks.positive? }
  check(failures, "PDF suffix-rule assertion ran (#{pdf_refused_checks} entries)") { pdf_refused_checks.positive? }
elsif pdf_gated_checks.zero? && pdf_public_checks.zero? && pdf_refused_checks.zero?
  if keys_in_content.zero?
    puts "  note no media entry carries a `pdf_archive_file`, so NEITHER the withhold"
    puts "       assertion nor the publish assertion ran on this build. The coming-soon-off"
    puts "       pass below runs both on synthetic entries."
  else
    puts "  note #{keys_in_content} media entr#{keys_in_content == 1 ? 'y carries' : 'ies carry'} a " \
         "`pdf_archive_file`, but site_live is false, so"
    puts "       every media page is a coming-soon shell and NEITHER the withhold nor"
    puts "       the publish assertion could run on this build. The coming-soon-off pass"
    puts "       below runs both, adding synthetic entries for the publish half."
  end
else
  puts "  ok   PDF gate exercised: #{pdf_gated_checks} withheld, #{pdf_public_checks} published, " \
       "#{pdf_refused_checks} refused for their suffix"
  if pdf_public_checks.zero?
    puts "  note no entry has `pdf_public: true`, so the PUBLISH half did not run on this"
    puts "       build. The withhold half (the default, and the security-relevant one) did;"
    puts "       the coming-soon-off pass below runs the publish half on a synthetic entry."
  end
end

# Repo-wide, and deliberately not scoped to _media: the invariant is that PDF
# BYTES never land in this PUBLIC repo at all, from any path — an editor upload,
# a hand-copied offprint, a well-meaning `assets/` commit. _site is excluded
# because a build legitimately materialises opted-in PDFs there; it is never
# committed (.gitignore).
# The skip list is matched against the path RELATIVE to the tree being scanned
# and as whole path segments: an absolute path would let a TMPDIR containing
# `/vendor/` or `/_site/` quietly skip the whole coming-soon-off copy, and a bare
# substring would let `xgit` stand in for `.git`.
pdf_scan_skip = %w[_site .git .cms-platform node_modules vendor e2e].freeze
pdf_bytes_in_repo = Dir.glob(File.join(ROOT, "**", "*.pdf"), File::FNM_CASEFOLD)
                       .map { |f| File.expand_path(f) }
                       .reject do |f|
                         rel = f.delete_prefix("#{ROOT}/")
                         rel.split("/")[0...-1].any? { |seg| pdf_scan_skip.include?(seg) }
                       end
check(failures, "no PDF bytes are committed to this public repo") do
  pdf_bytes_in_repo.empty?
end
unless pdf_bytes_in_repo.empty?
  pdf_bytes_in_repo.first(5).each { |f| puts "       stray PDF: #{f}" }
end

puts
puts "== Fonts are self-hosted, not fetched from Google =="
# A visitor's browser asking fonts.googleapis.com / fonts.gstatic.com sends that
# visitor's IP to Google, which is a poor fit for a privacy lawyer's site and
# costs a render-blocking third-party round trip. The two families live in
# assets/fonts/ (sources and OFL licenses in SOURCES.txt) and are declared by
# @font-face in jodidaniel.css. The hostnames are a lexical token, so this is a
# plain scan of every built text file rather than a parse.
GOOGLE_FONT_HOST_RE = /fonts\.(?:googleapis|gstatic)\.com/i
built_text_files = Dir.glob(File.join(SITE, "**", "*.{html,css,js,svg,xml,json}"))
google_font_refs = built_text_files.select do |f|
  File.read(f, encoding: "utf-8", invalid: :replace, undef: :replace).match?(GOOGLE_FONT_HOST_RE)
end
check(failures, "no built page or asset references fonts.googleapis.com / fonts.gstatic.com (#{built_text_files.size} files scanned)") do
  !built_text_files.empty? && google_font_refs.empty?
end
google_font_refs.first(5).each { |f| puts "       Google Fonts reference: #{f.delete_prefix("#{SITE}/")}" }

site_css = read(File.join(SITE, "assets", "css", "jodidaniel.css"))
font_faces = site_css.to_s.scan(/@font-face\s*\{[^}]*\}/m)
# dot.css (the full home page's look) declares Mona Sans; the swap and url
# checks below cover its @font-face too.
dot_font_faces = read(File.join(SITE, "assets", "css", "dot.css")).to_s.scan(/@font-face\s*\{[^}]*\}/m)
check(failures, "jodidaniel.css declares @font-face rules for Fraunces and Public Sans") do
  font_faces.any? { |b| b.include?("'Fraunces'") } && font_faces.any? { |b| b.include?("'Public Sans'") }
end
check(failures, "every @font-face sets font-display: swap (no invisible text while it loads)") do
  !font_faces.empty? && !dot_font_faces.empty? && (font_faces + dot_font_faces).all? { |b| b.match?(/font-display:\s*swap\b/) }
end
WOFF2_MAGIC = "wOF2".b
font_urls = (font_faces + dot_font_faces).flat_map { |b| b.scan(/url\(\s*['"]?([^'")\s]+)['"]?\s*\)/).flatten }
check(failures, "every @font-face url() is a same-site woff2 file that exists and starts with the woff2 magic") do
  !font_urls.empty? && font_urls.all? do |u|
    path = File.expand_path(u, File.join(SITE, "assets", "css"))
    !u.match?(%r{\A[a-z]+:|\A//}i) && path.start_with?("#{SITE}/") && path.end_with?(".woff2") &&
      File.file?(path) && File.binread(path, 4) == WOFF2_MAGIC
  end
end
check(failures, "assets/fonts/ ships an OFL license file for each family beside the fonts") do
  %w[OFL-Fraunces.txt OFL-PublicSans.txt OFL-MonaSans.txt SOURCES.txt].all? do |n|
    File.file?(File.join(SITE, "assets", "fonts", n))
  end
end
# The critical files are preloaded on every layout (home, media, 404) so the first paint does not
# wait for the stylesheet to discover them; `crossorigin` is required on a font
# preload or the browser fetches the file twice.
font_preload_pages = ["index.html", "404.html"] + Dir.glob(File.join(SITE, "media", "*", "index.html")).sort.first(1).map { |f| f.delete_prefix("#{SITE}/") }
font_preload_pages.each do |page|
  html = read(File.join(SITE, page))
  preloads = html.to_s.scan(/<link\b[^>]*>/m).select { |t| t.match?(/\brel="preload"/) }
  hrefs = preloads.map { |t| t[/\bhref="([^"]+)"/, 1] }.compact
  check(failures, "#{page} preloads 1-2 self-hosted woff2 files, each with crossorigin, each present in the build") do
    (1..2).cover?(hrefs.size) && preloads.all? { |t| t.match?(/\bcrossorigin\b/) && t.match?(/\bas="font"/) } &&
      hrefs.all? { |h| h.end_with?(".woff2") && File.file?(File.join(SITE, h)) }
  end
end

puts
puts "== The stylesheet is inlined and minified on the home, 404 and media pages =="
# jodidaniel.css was the only render-blocking request on these pages: a second
# round trip before first paint, 54% of it comments. _plugins/inline_css.rb now
# minifies it at build time and the layouts put it in a <style> (measured, slow
# 4G: first contentful paint 648 -> ~400 ms). The 404 inlines it too. The
# readable file stays the edited source. Parsed with scans of lexical tokens
# (<link>, <style>, url(), braces), not a CSS parser.
# The full home page (body.is-live) inlines dot.css, The Dot look; every other
# page, the coming-soon shell included, inlines jodidaniel.css.
css_sources = %w[jodidaniel.css dot.css].to_h do |name|
  code = File.read(File.join(ROOT, "assets", "css", name), encoding: "utf-8").gsub(%r{/\*.*?\*/}m, "")
  [name, code]
end
SECTION_PAGES = { "work" => "expertise", "career" => "experience", "built" => "accomplishments", "writing" => "media" }.freeze
# Pages that expand no home section of their own: her other accomplishments.
ALL_SECTION_PAGES = SECTION_PAGES.merge("recognition" => "recognition").freeze
section_page_files = ALL_SECTION_PAGES.keys.map { |dir| "#{dir}/index.html" }
inline_pages = ["index.html", "404.html"] + section_page_files + Dir.glob(File.join(SITE, "media", "*", "index.html")).sort.map { |f| f.delete_prefix("#{SITE}/") }
check(failures, "the build has the home page, the 404 and at least one media page to check (#{inline_pages.size} pages)") do
  inline_pages.size >= 3
end
inline_pages.each do |page|
  html = read(File.join(SITE, page)).to_s
  dot_page = page == "index.html" || section_page_files.include?(page)
  css_name = dot_page && html.match?(/<body\b[^>]*\bclass="[^"]*\bis-live\b/) ? "dot.css" : "jodidaniel.css"
  css_source_code = css_sources.fetch(css_name)
  css_source_rules = css_source_code.count("{")
  styles = html.scan(%r{<style\b[^>]*>(.*?)</style>}m).flatten
  inline = styles.find { |s| s.include?("@font-face") }.to_s
  sheet_links = html.scan(/<link\b[^>]*>/m).select { |t| t.match?(/\brel="stylesheet"/) }
  check(failures, "#{page} has no <link rel=stylesheet> to #{css_name} (nothing render-blocking)") do
    sheet_links.none? { |t| t.include?(css_name) }
  end
  check(failures, "#{page} inlines the stylesheet in a <style> element") do
    !inline.empty? && inline.include?("body") && inline.include?("@media")
  end
  # dot.css is written dense already, so only jodidaniel.css has the size test.
  shrink = css_name == "jodidaniel.css" ? 0.78 : 1.0
  check(failures, "#{page} inline CSS is minified: no comments, no newlines, under #{(shrink * 100).round}% of #{css_name} without comments (#{inline.bytesize} of #{css_source_code.bytesize} bytes)") do
    !inline.empty? && !inline.include?("/*") && !inline.include?("\n") && inline.bytesize < css_source_code.bytesize * shrink
  end
  check(failures, "#{page} inline CSS keeps every rule of #{css_name} (#{css_source_rules} braces)") do
    inline.count("{") == css_source_rules && inline.count("}") == css_source_rules
  end
  inline_font_urls = inline.scan(/url\(\s*["']?([^"')\s]+\.woff2)["']?\s*\)/).flatten
  check(failures, "#{page} inline @font-face urls are root-relative /assets/fonts/ paths to existing woff2 files (#{inline_font_urls.size})") do
    !inline_font_urls.empty? && !inline.include?("../fonts") && inline_font_urls.all? do |u|
      u.start_with?("/assets/fonts/") && File.file?(File.join(SITE, u)) && File.binread(File.join(SITE, u), 4) == WOFF2_MAGIC
    end
  end
end

puts
puts "== The font files are the four variable ones, each look within the weight budget =="
# Three variable files carry every weight jodidaniel.css sets: Fraunces roman
# (with its optical-size axis), Fraunces italic and Public Sans. The full home
# page's dot.css sets only Mona Sans (width and weight axes), so no page loads
# both sets: the budget is per look. Sizes are checked on the shipped bytes,
# and SOURCES.txt records each file's sha256.
FONT_BUDGET_BYTES = 160_000
FONT_LOOKS = {
  "jodidaniel.css" => %w[fraunces-latin-opsz-normal.woff2 fraunces-latin-wght-italic.woff2 public-sans-latin-wght-normal.woff2],
  "dot.css" => %w[mona-sans-latin-wdth-normal.woff2]
}.freeze
font_file_names = Dir.glob(File.join(SITE, "assets", "fonts", "*.woff2")).map { |f| File.basename(f) }.sort
check(failures, "exactly the four declared font files ship (#{font_file_names.join(", ")})") do
  font_file_names == FONT_LOOKS.values.flatten.sort
end
FONT_LOOKS.each do |look, files|
  look_bytes = files.sum { |f| File.file?(File.join(SITE, "assets", "fonts", f)) ? File.size(File.join(SITE, "assets", "fonts", f)) : 0 }
  check(failures, "the #{look} font files total at most #{FONT_BUDGET_BYTES} bytes (#{look_bytes})") { look_bytes <= FONT_BUDGET_BYTES }
end
sources_txt = read(File.join(SITE, "assets", "fonts", "SOURCES.txt")).to_s
check(failures, "SOURCES.txt records the sha256 of every self-hosted font file, matching the shipped bytes") do
  font_files = Dir.glob(File.join(SITE, "assets", "fonts", "*.woff2"))
  require "digest"
  !font_files.empty? && font_files.all? do |f|
    block = sources_txt[/^#{Regexp.escape(File.basename(f))}\n(.*?)(?=^\S|\z)/m, 1].to_s
    block.match?(/^  sha256 #{Digest::SHA256.file(f).hexdigest}$/)
  end
end

puts
puts "== Internal engineering notes are not served =="
# Jekyll COPIES anything it is not told to exclude, so a maintainer file added
# at the repo root or in a new directory is published by default — the failure
# is silent, and it is a leak of the wrong kind of detail (CONTENT-MODEL.md and
# AGENTS.md both describe the private media archive and how its gate works).
# Both were measured serving 200 from prod before `_config.yml` excluded them.
# Assert on the BUILT tree rather than on the exclude list: the invariant is
# "not published", and a future rename would leave an exclude-list check green
# while the file went back to being served.
INTERNAL_DOCS = %w[AGENTS.md CLAUDE.md README.md docs].freeze
INTERNAL_DOCS.each do |name|
  check(failures, "#{name} is NOT published to _site") do
    !File.exist?(File.join(SITE, name))
  end
end
# The catch-all: any OTHER markdown at the built root is almost certainly a
# maintainer note that slipped in. `.md` under _media/ etc. is rendered to HTML,
# so a surviving .md file here is a static copy, never a page.
stray_md = Dir.glob(File.join(SITE, "*.md")).map { |f| File.basename(f) }
check(failures, "no stray markdown is published at the site root") { stray_md.empty? }
stray_md.first(5).each { |f| puts "       stray markdown: /#{f}" }

puts "== Media: authored vs. appearances are separated =="
# The owner's request: separate media appearances/articles she is quoted in
# from things she authored/co-authored. The old flat five-category list mixed
# the two — Featured Articles held both a blog she writes AND an interview
# where a reporter quotes her, which read as if she'd written the interview.
# The five categories now live in two GROUPS (media_authored_cats /
# media_coverage_cats in _includes/media-categories.html) and are dual-maintained across
# THREE places: this seam's `category` options, those two lists in
# that include, and the `{% case page.category %}` default-label map in
# _layouts/media.html. Each leg below guards one of the three; the last group
# guards the actual invariant the owner asked for.
KNOWN_MEDIA_CATEGORIES = [
  "Articles & Commentary",
  "Briefs, Testimony & Reports",
  "Talks & Panels",
  "Podcasts & Interviews",
  "Press Coverage",
].freeze
# `article_url` is optional. Two entries without one: with no PDF the home row is
# plain text; with a public PDF it still links to its own page (MediaRules.home_href).
NO_LINK_FIXTURES = [
  ["#{PDF_FIXTURE_PREFIX}no-link", nil, false],
  ["#{PDF_FIXTURE_PREFIX}no-link-pdf", "verifier-fixture-no-link.pdf", true],
].freeze

# Leg 0: every _media/*.md's `category` is one of the five known values.
# Parsed with the `yaml` stdlib (AGENTS.md), never a regex/line-scan.
media_category_by_slug = {}
media_src_fm_by_slug = {}
media_src.each do |src|
  slug = File.basename(src, ".md")
  # media_front_matter permits Date: the /admin date picker saves `sort_date`
  # unquoted, and a bare safe_load raises on it (cms-platform#1068).
  fm = media_front_matter(src) || {}
  category = fm["category"]
  media_category_by_slug[slug] = category
  media_src_fm_by_slug[slug] = [src, fm]
  check(failures, "_media/#{slug}.md category #{category.inspect} is one of the five known values") do
    KNOWN_MEDIA_CATEGORIES.include?(category)
  end
end
media_drafts.each do |src|
  category = (media_front_matter(src) || {})["category"]
  check(failures, "draft _media/#{File.basename(src, ".md")}.md category #{category.inspect} is one of the five known values") do
    KNOWN_MEDIA_CATEGORIES.include?(category)
  end
end

# Leg 1 (the seam) vs leg 2 (the layout): the seam's `category` options must
# equal the UNION of _layouts/home.html's two category lists. The seam is
# parsed with YAML (reuses `media_seam_fields`, already parsed above); the
# layout is Liquid, not YAML, so its two lists are read by extracting the
# literal `split: "|"` string — the same text-level technique this script
# already uses elsewhere (ARTICLE_LABEL_RE, PDF_HREF_RE) to read templated
# content that isn't itself a structured format.
# The lists live in _includes/media-categories.html, which the home page and /writing/ both read.
home_layout_src = read(File.join(ROOT, "_includes", "media-categories.html"))
authored_cats_literal = home_layout_src && home_layout_src[/assign media_authored_cats = "([^"]*)" \| split: "\|"/, 1]
coverage_cats_literal = home_layout_src && home_layout_src[/assign media_coverage_cats = "([^"]*)" \| split: "\|"/, 1]
check(failures, "_includes/media-categories.html defines media_authored_cats and media_coverage_cats") do
  !authored_cats_literal.nil? && !coverage_cats_literal.nil?
end
authored_categories = authored_cats_literal.to_s.split("|")
coverage_categories = coverage_cats_literal.to_s.split("|")
layout_categories = (authored_categories + coverage_categories).sort

seam_category_field = media_seam_fields["category"]
seam_category_options = (seam_category_field && seam_category_field["options"]).to_a.sort
check(
  failures,
  "seam's category options == union of _includes/media-categories.html's two category lists -- " \
  "seam has #{seam_category_options.inspect}, layout has #{layout_categories.inspect}"
) { seam_category_options == layout_categories }

# Leg 3: _layouts/media.html's `{% case page.category %}` has a `when` for
# each of the five — this is the leg with no other guard today (the #194
# label map there was never cross-checked against anything until now).
media_layout_src = read(File.join(ROOT, "_layouts", "media.html"))
media_layout_whens = media_layout_src.to_s.scan(/when "([^"]+)"/).flatten
KNOWN_MEDIA_CATEGORIES.each do |cat|
  check(failures, "_layouts/media.html's {% case page.category %} has a `when \"#{cat}\"`") do
    media_layout_whens.include?(cat)
  end
end

# The actual invariant the owner asked for: on the built home page, both
# group headings render, and every authored-group item's title appears
# BEFORE every coverage-group item's title. Vacuous while site_live is
# false (coming-soon mode hides the whole Media section) — same conditional posture
# as the other checks coming-soon mode hides in this file (note, not a failure).
if home_html.to_s.include?('<section id="media"')
  settings_yaml_for_media = YAML.safe_load(read(File.join(ROOT, "_data", "settings.yml")) || "") || {}
  authored_heading = settings_yaml_for_media.dig("section_headings", "media_authored_heading").to_s
  coverage_heading = settings_yaml_for_media.dig("section_headings", "media_coverage_heading").to_s

  check(failures, "built home page includes the authored-group heading #{authored_heading.inspect}") do
    !authored_heading.empty? && home_html.include?(CGI.escapeHTML(authored_heading))
  end
  check(failures, "built home page includes the coverage-group heading #{coverage_heading.inspect}") do
    !coverage_heading.empty? && home_html.include?(CGI.escapeHTML(coverage_heading))
  end

  # Each item is placed by its own row id, not by where its title first occurs: a
  # short title can also sit inside a longer one in the other group.
  authored_indices = media_category_by_slug.filter_map do |slug, cat|
    next unless authored_categories.include?(cat)
    src, fm = media_src_fm_by_slug[slug]
    MediaRules.row_index(home_html, src, fm)
  end
  coverage_indices = media_category_by_slug.filter_map do |slug, cat|
    next unless coverage_categories.include?(cat)
    src, fm = media_src_fm_by_slug[slug]
    MediaRules.row_index(home_html, src, fm)
  end

  check(failures, "built home page has both authored-group and coverage-group items to order") do
    !authored_indices.empty? && !coverage_indices.empty?
  end
  check(
    failures,
    "every authored-group item title appears BEFORE every coverage-group item title -- " \
    "authored max index #{authored_indices.max.inspect}, coverage min index #{coverage_indices.min.inspect}"
  ) do
    !authored_indices.empty? && !coverage_indices.empty? && authored_indices.max < coverage_indices.min
  end
else
  gate_hidden(failures, "the authored-vs-coverage heading/ordering checks")
end

puts "== Upcoming Events (Jodi 2026-08-30 feedback) =="
# _events/ is a NEW folder collection (feedback item 3), ordered by
# `start_date` rather than `weight` like every sibling collection above --
# see the comment on `events:` in _config.yml. Front matter is parsed with
# the `yaml` stdlib (AGENTS.md), never a regex/line-scan.
events_src = Dir[File.join(ROOT, "_events", "*.md")].sort
# An empty _events/ is a real state: finished events move to Writing, talks &
# press on their own (cms.past_events in _config.yml), so the last one leaving
# empties the folder. The Events section and its nav link are then not built
# (the nav check below asserts the link is gone).
puts "  note _events/ is empty: no upcoming events to check" if events_src.empty?
# Jekyll drops `published: false` documents, so these are what the layout's
# site.events holds. With none, the Events section and its nav link are not
# built, and the checks below that look for them say so instead.
shown_events_src = events_src.reject do |src|
  fm = (read(src) || "")[/\A---\s*\n(.*?)\n---/m, 1]
  data = fm && (YAML.safe_load(fm, permitted_classes: [Date]) rescue nil)
  data.is_a?(Hash) && data["published"] == false
end
no_shown_events = shown_events_src.empty?

EVENT_DATE_RE = /\A\d{4}-\d{2}-\d{2}\z/
# An event date as its ISO String, or nil when it is not a YYYY-MM-DD day.
def event_iso_date(value)
  return value.iso8601 if value.is_a?(Date)
  return nil unless value.is_a?(String) && value.match?(EVENT_DATE_RE)

  Date.iso8601(value).iso8601
rescue Date::Error
  nil
end
events_by_slug = {}
events_src.each do |src|
  slug = File.basename(src, ".md")
  raw = read(src)
  fm_match = raw && raw.match(/\A---\s*\n(.*?)\n---\s*\n?/m)
  check(failures, "_events/#{slug}.md front matter parses as YAML") { !fm_match.nil? }
  next unless fm_match

  # `permitted_classes: [Date]` is load-bearing, not boilerplate. A bare
  # `YAML.safe_load` RAISES Psych::DisallowedClass the moment it meets an
  # unquoted `start_date: 2026-10-14` -- which is precisely the mistake the
  # next check exists to report. The script then died at this line with a raw
  # Psych backtrace instead of the one-line FAIL below, and, worse, took every
  # remaining assertion in this file down with it (the above-the-fold group
  # and the seam<->layout cross-check never ran), so a second unrelated
  # regression in the same run would have been invisible. Permitting Date here
  # lets the value through AS a Date so the `is_a?(String)` check can report it
  # properly and the run continues. Rescue anything else Psych can raise for
  # the same reason: a malformed entry must fail as a named assertion, never as
  # a stack trace.
  fm = begin
    YAML.safe_load(fm_match[1], permitted_classes: [Date])
  rescue Psych::Exception
    nil
  end || {}
  events_by_slug[slug] = fm

  check(failures, "_events/#{slug}.md front matter is a YAML mapping") { fm.is_a?(Hash) && !fm.empty? }
  next unless fm.is_a?(Hash)

  # Decap's `string` widget saves `start_date: 2027-01-14` without quotes,
  # which YAML reads as a Date; a hand edit may quote it, which stays a
  # String. _plugins/event_dates.rb turns both into the same ISO String before
  # the layout sorts on it, so either spelling is accepted here, as long as it
  # is a real YYYY-MM-DD day.
  start_iso = event_iso_date(fm["start_date"])
  check(failures, "_events/#{slug}.md start_date is a YYYY-MM-DD date") { !start_iso.nil? }
  # end_date is optional; when set it must be a YYYY-MM-DD date too (the
  # browser compares it as a string to drop a finished event) and not before
  # the start, or the event would vanish before it began.
  if fm.key?("end_date") && !(fm["end_date"].nil? || fm["end_date"] == "")
    check(failures, "_events/#{slug}.md end_date is a YYYY-MM-DD date on or after start_date") do
      end_iso = event_iso_date(fm["end_date"])
      !end_iso.nil? && !start_iso.nil? && end_iso >= start_iso
    end
  end
  check(failures, "_events/#{slug}.md has a non-empty title") do
    fm["title"].is_a?(String) && !fm["title"].strip.empty?
  end
  # The DocumentDrop trap (docs/CONTENT-MODEL.md, and the AGENTS.md list of
  # reserved front-matter keys): `url` and `date` are both DocumentDrop
  # accessors that shadow a same-named front-matter key before Liquid ever
  # sees it. That's exactly why this collection's fields are `event_url` and
  # `start_date`, never `url`/`date` -- and why a stray top-level `url:` or
  # `date:` here is a regression, not a style nit.
  check(failures, "_events/#{slug}.md has no top-level `url:` key (DocumentDrop shadow)") do
    !fm.key?("url")
  end
  check(failures, "_events/#{slug}.md has no top-level `date:` key (DocumentDrop shadow)") do
    !fm.key?("date")
  end
end

home_html_for_events = read(File.join(SITE, "index.html"))
if home_html_for_events && home_html_for_events.include?('<section id="events"')
  events_by_slug.each_value do |fm|
    title = fm["title"].to_s
    check(failures, "built home page includes event title #{title.inspect}") do
      home_html_for_events.include?(title)
    end
    event_end = fm["end_date"].to_s.empty? ? fm["start_date"].to_s : fm["end_date"].to_s
    check(failures, "built home page marks #{title.inspect} with data-event-end=\"#{event_end}\" (drops off once it ends)") do
      home_html_for_events.include?(%(data-event-end="#{event_end}"))
    end
    date_display = fm["date_display"].to_s
    next if date_display.empty? # guarded {% if %} in the layout; nothing to find

    check(failures, "built home page includes event date_display #{date_display.inspect}") do
      home_html_for_events.include?(date_display)
    end
  end

  check(failures, "built home page loads assets/js/upcoming-events.js after the events section") do
    home_html_for_events.include?('<script src="/assets/js/upcoming-events.js"></script>')
  end

  expected_order = events_by_slug.values.sort_by { |fm| fm["start_date"].to_s }.map { |fm| fm["title"].to_s }
  found_order = events_by_slug.values.map { |fm| fm["title"].to_s }
                               .select { |t| home_html_for_events.include?(t) }
                               .sort_by { |t| home_html_for_events.index(t) }
  check(
    failures,
    "events appear in the built page in start_date order -- found #{found_order.inspect}, " \
    "expected #{expected_order.inspect}"
  ) { found_order == expected_order }
elsif no_shown_events
  puts "  note no shown events: the built page has no Events section to check"
  check(failures, "with no shown events, the built page has no Events section") do
    !home_html_for_events.to_s.include?('<section id="events"')
  end
else
  # Same conditional posture as the #196 nav-anchor check and the PDF checks
  # above: say out loud that this didn't run, rather than let an unrelated
  # pass (or an empty failures array) imply coverage coming-soon mode is hiding.
  gate_hidden(failures, "the built-page event title/date_display/order checks")
end

puts "== Event and media text fields print HTML-escaped =="
# Regression guard: _layouts/home.html and _layouts/media.html print each
# `_events` / `_media` text field with Liquid `| escape`. Existing titles carry a
# raw `&` ("Providers & Payers"), so an unescaped layout would emit `&` where
# `&amp;` belongs, and this check would fail rather than pass vacuously. The
# expected string is Ruby's stdlib CGI.escapeHTML, the same escaping Liquid's
# `escape` filter applies. The body outputs are plain `| escape` (smartify is
# only in media.html's <head>), so no further normalization is applied.
ESCAPED_EVENT_FIELDS = %w[title org location session].freeze
ESCAPED_MEDIA_FIELDS = %w[title source].freeze
escape_home_html = read(File.join(SITE, "index.html"))
if escape_home_html && (escape_home_html.include?('<section id="events"') ||
                         (no_shown_events && escape_home_html.include?('<section id="media"')))
  shown_events_src.each do |src|
    slug = File.basename(src, ".md")
    fm = media_front_matter(src) or next
    ESCAPED_EVENT_FIELDS.each do |field|
      value = fm[field]
      next unless value.is_a?(String) && !value.strip.empty?

      expected = CGI.escapeHTML(value)
      check(failures, "index.html prints _events/#{slug}.md #{field} escaped (expected #{expected.inspect})") do
        escape_home_html.include?(expected)
      end
    end
  end
  media_src.each do |src|
    slug = File.basename(src, ".md")
    fm = media_front_matter(src) or next
    item_page = read(MediaRules.page_path(SITE, src, fm))
    ESCAPED_MEDIA_FIELDS.each do |field|
      value = fm[field]
      next unless value.is_a?(String) && !value.strip.empty?

      expected = CGI.escapeHTML(value)
      check(failures, "writing/index.html prints _media/#{slug}.md #{field} escaped (expected #{expected.inspect})") do
        writing_html.to_s.include?(expected)
      end
      check(failures, "media/#{slug}/index.html prints #{field} escaped (expected #{expected.inspect})") do
        !item_page.nil? && item_page.include?(expected)
      end
    end
  end
else
  gate_hidden(failures, "the escaped event/media field checks")
end

puts "== Past events live in Talks & Panels, not Upcoming Events =="
# 2026-10-05: UNIFY had already happened but still sat in Upcoming Events. It
# was moved to the Talks & Panels list rather than deleted (the record of a
# talk is worth keeping). 2026-10-31: Jodi confirmed she also spoke at ADAPT
# (she moderated a panel there), so it moves the same way. She did not speak
# at the DHNY Summit, so it is removed instead. 2026-11-04: her DirectTrust
# session was found (she moderated the AI governance plenary panel), so it
# moves too. The layout deliberately has
# no date filter (docs/CONTENT-MODEL.md, "Past events are not auto-hidden"), so
# this is a fixed-list source check, never a comparison with today's date: each
# moved event must still be a Talks & Panels media item carrying its original
# event page, and must not be back in _events/; each removed event must not be
# back in _events/ either.
MOVED_PAST_EVENTS = {
  "UNIFY: Convening for Quality" => "https://www.jointcommission.org/en-us/unify-convening-for-quality",
  "ADAPT" => "https://adapt-conference.com/agenda/",
  "DirectTrust Annual Conference" => "https://directtrust.org/conference",
}.freeze
talk_urls = media_src.filter_map do |src|
  fm = media_front_matter(src)
  fm["article_url"] if fm && fm["category"] == "Talks & Panels"
end
upcoming_urls = events_by_slug.values.filter_map { |fm| fm["event_url"] if fm.is_a?(Hash) }
MOVED_PAST_EVENTS.each do |name, url|
  check(failures, "#{name} is a Talks & Panels media item linking #{url}") { talk_urls.include?(url) }
  check(failures, "#{name} is no longer listed in Upcoming Events (_events/)") { !upcoming_urls.include?(url) }
end
REMOVED_PAST_EVENTS = {
  "DHNY Summit" => "https://www.dhnysummit.com/",
}.freeze
REMOVED_PAST_EVENTS.each do |name, url|
  check(failures, "#{name} is no longer listed in Upcoming Events (_events/)") { !upcoming_urls.include?(url) }
end

puts "== Above the fold: blurb + nav (Jodi 2026-08-30 feedback) =="
# Feedback item 2: the one-sentence `lead` and the nav pills both have to
# land inside the first viewport; the full bio moves below them. The pixel
# measurement itself isn't reproducible in pure Ruby (check it in a browser)
# but the DOM ordering that makes it *possible* is, and that's what a careless future edit -- one
# that moves .intro-bio back above the nav, say -- would silently undo with
# no build error. This checks that ordering, not the pixels.
about_yaml_for_lead = YAML.safe_load(read(File.join(ROOT, "_data", "about.yml")) || "") || {}
# The owner blanked `lead` and `intro_heading` on 2026-12-01; both stay editable, so the keys
# must still be there as strings, and a lead that is set must still sit above the bio.
check(failures, "_data/about.yml keeps `lead` and `intro_heading` as strings (blank is allowed)") do
  about_yaml_for_lead["lead"].is_a?(String) && about_yaml_for_lead["intro_heading"].is_a?(String)
end

home_html_for_fold = read(File.join(SITE, "index.html"))
lead_idx = home_html_for_fold&.index('class="intro-lead"')
nav_idx  = home_html_for_fold&.index('class="intro-nav"')
bio_idx  = home_html_for_fold&.index('class="intro-bio"')

if nav_idx && bio_idx
  check(failures, "built page: .intro-lead, when there is a lead, precedes .intro-bio (blurb sits above the bio)") do
    lead_idx.nil? ? about_yaml_for_lead["lead"].to_s.strip.empty? : lead_idx < bio_idx
  end
  check(failures, "built page: .intro-nav precedes .intro-bio (nav sits above the bio)") do
    nav_idx < bio_idx
  end
else
  gate_hidden(failures, "the intro-lead/intro-nav/intro-bio ordering check")
end

puts "== admin seam <-> layout section ids stay in step =="
# The `anchor` select's `options:` (site_about -> nav -> anchor, in the admin
# seam) is DUAL-MAINTAINED with the `<section id="...">` set _layouts/home.html
# actually renders -- see docs/CONTENT-MODEL.md's "About nav anchors are a
# closed set" section, and the comment on `anchor` in admin/collections.site.yml
# itself. A mismatch either offers a picker option nobody can jump to, or
# leaves a real section unreachable from the nav picker, with no build error
# either way. Reuses `seam_yaml`, already parsed above for the media-seam
# checks (`yaml` stdlib, never a regex/line-scan over this flow-mapping file).
site_about_seam = seam_yaml.is_a?(Array) ? seam_yaml.find { |c| c.is_a?(Hash) && c["name"] == "site_about" } : nil
check(failures, "admin seam has a `site_about` file collection") { !site_about_seam.nil? }

about_file_seam = site_about_seam && (site_about_seam["files"] || []).find { |f| f.is_a?(Hash) && f["name"] == "about" }
about_seam_fields = (about_file_seam && about_file_seam["fields"]).to_a

check(failures, "admin seam's site_about offers a `lead` field") do
  about_seam_fields.any? { |f| f.is_a?(Hash) && f["name"] == "lead" }
end

nav_seam_field = about_seam_fields.find { |f| f.is_a?(Hash) && f["name"] == "nav" }
anchor_seam_field = (nav_seam_field && nav_seam_field["fields"]).to_a.find { |f| f.is_a?(Hash) && f["name"] == "anchor" }
# Decap select options are either a bare string or a { label, value } mapping
# (the label is what the editor sees; the value is what gets saved). Compare
# the saved values, since those are what must match a section id.
anchor_seam_options = (anchor_seam_field && anchor_seam_field["options"]).to_a.map do |opt|
  opt.is_a?(Hash) ? opt["value"].to_s : opt.to_s
end

home_html_for_ids = read(File.join(SITE, "index.html"))
all_section_ids = home_html_for_ids.to_s.scan(/<section\s+id="([a-z-]+)"/).flatten.uniq

if all_section_ids.empty?
  gate_hidden(failures, "the admin-seam <-> layout section-id cross-check")
else
  # The Events section is not built while there are no shown events, but its
  # picker option stays: the next event brings the section back.
  expected_ids = (all_section_ids - ["about"])
  expected_ids |= ["events"] if no_shown_events
  expected_ids = expected_ids.sort
  actual_options = anchor_seam_options.sort
  check(
    failures,
    "admin seam's anchor options == built section ids minus \"about\" -- " \
    "seam has #{actual_options.inspect}, built page has #{expected_ids.inspect}"
  ) { actual_options == expected_ids }
end

events_seam = seam_yaml.is_a?(Array) ? seam_yaml.find { |c| c.is_a?(Hash) && c["name"] == "events" } : nil
check(failures, "admin seam has an `events` folder collection") { !events_seam.nil? }
events_seam_field_names = (events_seam && events_seam["fields"]).to_a.filter_map { |f| f["name"] if f.is_a?(Hash) }.sort
# `published` is read by Jekyll itself (the Hidden switch, inverted), not the layout.
expected_event_fields = %w[date_display end_date event_url location org published session start_date title].sort
check(
  failures,
  "admin seam's events fields == what the layout reads -- seam has #{events_seam_field_names.inspect}, " \
  "expected #{expected_event_fields.inspect}"
) { events_seam_field_names == expected_event_fields }

# Every item in a collection with the Hidden switch states `published`. The
# platform's `hidden-switch` widget reads a missing key as shown, but a plain boolean
# (what these collections used until cms-platform v0.1.213) read it as off and
# hid the item on its next save, and an explicit key is what Jekyll reads.
%w[_expertise _experience _accomplishments _media _education _events].each do |dir|
  Dir.glob(File.join(dir, "*.md")).sort.each do |src|
    fm = YAML.safe_load(File.read(src, encoding: "UTF-8")[/\A---\s*\n(.*?)\n---/m, 1].to_s, permitted_classes: [Date]) || {}
    check(failures, "#{src} states published: true or false") { [true, false].include?(fm["published"]) }
  end
end

puts "== accessibility: WCAG 2.2 AA (contrast, landmarks, headings, reduced motion) =="
# The audit's axe-core run found 27 text nodes in #8a9aaa at 2.75-2.88:1 and no <main>,
# skip link or <h2> section titles, and the entrance fade-in kept content invisible for up to
# 2.2 s under prefers-reduced-motion. The rules live in scripts/a11y_rules.rb (tested by
# scripts/test-a11y-rules.rb); the built pages are read with kramdown's HTML parser, not a regex.
a11y_css = read(File.join(ROOT, "assets", "css", "jodidaniel.css")).to_s
low_contrast = A11yRules.low_contrast_text(a11y_css)
check(failures, "every solid text color in jodidaniel.css reaches #{A11yRules::MIN_RATIO}:1 on its surface") do
  low_contrast.empty?
end
low_contrast.each { |offender| puts "       ^ #{offender}" }
# The page background is one solid paper color (no gradient), so the tagline and footer are
# ordinary text on it: their colors are read from the stylesheet and scored like any other.
page_bg = A11yRules.css_rules(a11y_css).find { |sel, _decls, at| sel == "body" && at.nil? }&.dig(1, "background").to_s
check(failures, "the page background is one solid color (#{page_bg.inspect}), so no text sits on a gradient") do
  !A11yRules.parse_hex(page_bg).nil? && A11yRules.gradient_stops(a11y_css).nil?
end
{ ".tagline" => "the header tagline", "footer" => "the footer" }.each do |selector, label|
  color = A11yRules.css_rules(a11y_css).find { |sel, _decls, at| sel == selector && at.nil? }&.dig(1, "color").to_s
  check(failures, "#{label} (#{color}) reaches #{A11yRules::MIN_RATIO}:1 on the page background") do
    A11yRules.parse_hex(color) && A11yRules.parse_hex(page_bg) && A11yRules.contrast_ratio(color, page_bg) >= A11yRules::MIN_RATIO
  end
end
check(failures, "jodidaniel.css shows .animate-in content under prefers-reduced-motion (after the fade-in rule)") do
  A11yRules.reduced_motion_shows_content?(a11y_css)
end
suppressed_outlines = A11yRules.suppressed_focus_outlines(a11y_css)
check(failures, "jodidaniel.css removes the focus outline only from the tabindex=\"-1\" script/skip-link targets") do
  suppressed_outlines.empty?
end
suppressed_outlines.each { |selector| puts "       ^ #{selector}" }

header_name = YAML.safe_load(read(File.join(ROOT, "_data", "header.yml")) || "")["name"].to_s
a11y_pages = { "home page" => [File.join(SITE, "index.html"), true] }
ALL_SECTION_PAGES.each_key { |dir| a11y_pages["/#{dir}/ page"] = [File.join(SITE, dir, "index.html"), false] }
media_src.each do |src|
  a11y_pages["#{File.basename(src, '.md')} item page"] = [MediaRules.page_path(SITE, src, media_front_matter(src)), false]
end
a11y_open = home_html.to_s.include?('<section id="about"')
if a11y_open
  a11y_pages.each do |label, (path, home)|
    html = read(path)
    problems = html ? A11yRules.page_problems(html, home: home) : ["page not built at #{path}"]
    check(failures, "built #{label}: <main>, skip link, heading order and image sizes are in place") { problems.empty? }
    problems.each { |problem| puts "       ^ #{problem}" }
  end
else
  gate_hidden(failures, "the built-page landmark/skip-link/heading checks")
end

puts "== section pages (/work/, /career/, /built/, /writing/) follow coming-soon mode =="
# The four pages expand four home sections, so they carry the bio and must be
# hidden exactly like the home page while the site is coming soon: only the
# coming-soon shell, noindex, no heading in the <head> or body, and no entry in
# sitemap.xml (_layouts/section-page.html + _plugins/section_pages.rb). Once
# live, each is in the sitemap with its /admin heading as its title and h1.
settings_for_pages = YAML.safe_load(read(File.join(ROOT, "_data", "settings.yml")) || "") || {}
pages_live = settings_for_pages["site_live"] == true
header_name_for_pages = (YAML.safe_load(read(File.join(ROOT, "_data", "header.yml")) || "") || {})["name"].to_s
sitemap_xml = read(File.join(SITE, "sitemap.xml")).to_s
item_titles = lambda do |dir|
  Dir[File.join(ROOT, dir, "*.md")].filter_map do |src|
    fm = media_front_matter(src)
    fm["title"].to_s if fm && fm["published"] != false && !fm["title"].to_s.strip.empty?
  end
end
item_field = lambda do |dir, field|
  Dir[File.join(ROOT, dir, "*.md")].filter_map do |src|
    fm = media_front_matter(src)
    fm[field].to_s if fm && fm["published"] != false && !fm[field].to_s.strip.empty?
  end
end
bio_strings = %w[_expertise _experience _accomplishments _media].flat_map { |dir| item_titles.call(dir) }.uniq
check(failures, "there are bio titles to look for on the section pages (#{bio_strings.size})") { bio_strings.size > 20 }
ALL_SECTION_PAGES.each do |dir, anchor|
  html = read(File.join(SITE, dir, "index.html"))
  check(failures, "/#{dir}/ is built") { !html.nil? }
  next unless html

  heading = JodiSectionPages.heading(settings_for_pages, anchor)
  check(failures, "/#{dir}/ has a heading in _data/settings.yml (section_pages.#{anchor}.heading or its section heading)") { !heading.empty? }
  in_sitemap = sitemap_xml.include?("/#{dir}/</loc>")
  body = html.sub(%r{\A.*?<body\b}m, "<body")
  if pages_live
    check(failures, "/#{dir}/ is in sitemap.xml once the site is live") { in_sitemap }
    check(failures, "/#{dir}/ <title> starts with its heading #{heading.inspect}") do
      # jekyll-seo-tag sets typographic apostrophes in the title.
      html.match?(%r{<title>#{Regexp.escape(CGI.escapeHTML(heading.gsub("'", "\u2019")))} \| })
    end
    check(failures, "/#{dir}/ share title leads with her name") do
      html.include?(%(<meta property="og:title" content="#{CGI.escapeHTML(header_name_for_pages)} | ))
    end
    check(failures, "/#{dir}/ has its heading as the page's h1") do
      html.include?(%(<h1 class="page-title">#{CGI.escapeHTML(heading)}</h1>))
    end
    check(failures, "/#{dir}/ links home from her name and loads the color-set switcher") do
      html.include?('<p class="site-name"><a href="/">') && html.include?('src="/assets/js/color-sets.js"')
    end
  else
    check(failures, "/#{dir}/ is NOT in sitemap.xml while the site is coming soon") { !in_sitemap }
    check(failures, "/#{dir}/ is noindex and serves only the site name as its title while coming soon") do
      html.include?('<meta name="robots" content="noindex,nofollow">') &&
        html.include?("<title>#{CGI.escapeHTML(settings_for_pages.dig("seo", "site_title").to_s)}</title>") &&
        !html.include?('property="og:title"')
    end
    check(failures, "/#{dir}/ renders only the coming-soon shell (no <main>, no heading #{heading.inspect})") do
      body.include?('class="is-gated"') && !body.include?("<main") &&
        !body.include?(CGI.escapeHTML(heading))
    end
    leaked = bio_strings.select { |t| html.include?(CGI.escapeHTML(t)) }
    check(failures, "/#{dir}/ leaks no bio title while coming soon (found #{leaked.first(3).inspect})") { leaked.empty? }
  end
end

Dir[File.join(ROOT, "_accomplishments", "*.md")].sort.each do |src|
  group = (media_front_matter(src) || {})["group"]
  check(failures, "#{File.basename(src)} says where it shows (group: built or other, found #{group.inspect})") do
    %w[built other].include?(group)
  end
end
acc_seam = seam_yaml.is_a?(Array) ? seam_yaml.find { |c| c.is_a?(Hash) && c["name"] == "accomplishments" } : nil
acc_group_field = (acc_seam && acc_seam["fields"]).to_a.find { |f| f.is_a?(Hash) && f["name"] == "group" }
check(failures, "admin seam's accomplishments offer the Where It Shows select (built / other)") do
  acc_group_field && acc_group_field["widget"] == "select" &&
    acc_group_field["options"].to_a.map { |o| o.is_a?(Hash) ? o["value"] : o }.sort == %w[built other]
end

if pages_live
  home_live = home_html.to_s
  about_for_pages = YAML.safe_load(read(File.join(ROOT, "_data", "about.yml")) || "") || {}
  intro_nav = home_live[%r{<nav class="intro-nav">.*?</nav>}m].to_s
  about_for_pages["nav"].to_a.each do |entry|
    anchor = entry.is_a?(Hash) ? entry["anchor"].to_s : ""
    dir = SECTION_PAGES.key(anchor)
    next if anchor == "events" && no_shown_events

    target = dir ? "/#{dir}/" : "##{anchor}"
    check(failures, "home intro nav #{entry["label"].to_s.inspect} links to #{target}") do
      intro_nav.include?(%(href="#{target}"))
    end
  end
  SECTION_PAGES.each do |dir, anchor|
    label = settings_for_pages.dig("section_pages", anchor, "see_all_label").to_s
    section = home_live[%r{<section id="#{anchor}".*?</section>}m].to_s
    check(failures, "home #{anchor} section ends with its #{label.inspect} pill to /#{dir}/") do
      !label.empty? && section.include?(%(<a class="see-all" href="/#{dir}/">#{CGI.escapeHTML(label)}<))
    end
  end

  # Shortened on the home page, whole on its own page.
  home_expertise = home_live[%r{<section id="expertise".*?</section>}m].to_s
  home_experience = home_live[%r{<section id="experience".*?</section>}m].to_s
  work_html = read(File.join(SITE, "work", "index.html")).to_s
  career_html = read(File.join(SITE, "career", "index.html")).to_s
  built_html = read(File.join(SITE, "built", "index.html")).to_s
  { "_expertise" => [home_expertise, work_html, "/work/"], "_experience" => [home_experience, career_html, "/career/"] }.each do |dir, (home_part, page_html, page_name)|
    item_titles.call(dir).each do |title|
      check(failures, "home and #{page_name} both show #{dir} title #{title.inspect}") do
        home_part.include?(CGI.escapeHTML(title)) && page_html.include?(CGI.escapeHTML(title))
      end
    end
    item_field.call(dir, "description").each do |desc|
      check(failures, "#{dir} description #{desc[0, 40].inspect}... is on #{page_name}, not on the home page") do
        page_html.include?(CGI.escapeHTML(desc)) && !home_part.include?(CGI.escapeHTML(desc))
      end
    end
  end
  # What She Helped Build lists the items she helped create (`group: built`);
  # the rest (`group: other`: honors, boards, roles) are only on /recognition/.
  recognition_html = read(File.join(SITE, "recognition", "index.html")).to_s
  acc_shown = Dir[File.join(ROOT, "_accomplishments", "*.md")].sort.filter_map do |src|
    fm = media_front_matter(src)
    fm if fm && fm["published"] != false
  end
  acc_built = acc_shown.reject { |fm| fm["group"] == "other" }.map { |fm| fm["title"].to_s }
  acc_other = acc_shown.select { |fm| fm["group"] == "other" }.map { |fm| fm["title"].to_s }
  acc_count = settings_for_pages.dig("section_pages", "accomplishments", "home_count").to_i
  home_acc = home_live[%r{<section id="accomplishments".*?</section>}m].to_s
  check(failures, "home shows #{[acc_count, acc_built.size].min} of #{acc_built.size} helped-build accomplishments (section_pages.accomplishments.home_count)") do
    acc_count.positive? && home_acc.scan("<li>").size == [acc_count, acc_built.size].min
  end
  check(failures, "there are accomplishments in both groups (#{acc_built.size} built, #{acc_other.size} other)") do
    !acc_built.empty? && !acc_other.empty?
  end
  acc_built.each do |title|
    check(failures, "/built/ shows helped-build #{title.inspect}, and /recognition/ does not") do
      built_html.include?(CGI.escapeHTML(title)) && !recognition_html.include?(CGI.escapeHTML(title))
    end
  end
  acc_other.each do |title|
    check(failures, "/recognition/ shows #{title.inspect}, and neither the home page nor /built/ does") do
      recognition_html.include?(CGI.escapeHTML(title)) && !built_html.include?(CGI.escapeHTML(title)) &&
        !home_live.include?(CGI.escapeHTML(title))
    end
  end
  check(failures, "home What She Helped Build, and /built/, link to /recognition/; /recognition/ links back to /built/") do
    home_acc.include?('<a class="see-all" href="/recognition/">') && built_html.include?('<a class="see-all" href="/recognition/">') &&
      recognition_html.include?('<a class="see-all" href="/built/">')
  end
  media_count = settings_for_pages.dig("section_pages", "media", "home_count").to_i
  home_media = home_live[%r{<section id="media".*?</section>}m].to_s
  media_src.group_by { |src| (media_front_matter(src) || {})["category"] }.each do |category, items|
    shown = items.count { |src| MediaRules.row_rendered?(home_media, src, media_front_matter(src)) }
    check(failures, "home shows the newest #{[media_count, items.size].min} of #{items.size} #{category} items (section_pages.media.home_count)") do
      media_count.positive? && shown == [media_count, items.size].min
    end
  end
  check(failures, "/writing/ shows every media item (#{media_src.size})") do
    media_src.all? { |src| MediaRules.row_rendered?(writing_html.to_s, src, media_front_matter(src)) }
  end
  check(failures, "/writing/ has the category filter (hidden until scripted) and year groups") do
    writing_html.to_s.include?('id="writing-filter"') && writing_html.to_s.match?(/<div class="writing-filter"[^>]* hidden>/) &&
      writing_html.to_s.include?('<h2 class="writing-year-heading">')
  end
  check(failures, "home page loads the color-set switcher") { home_live.include?('src="/assets/js/color-sets.js"') }
else
  gate_hidden(failures, "the home nav / see-all / shortened-section checks")
end

puts "== color bands: every set meets WCAG AA; the switcher runs only on preview hosts =="
dot_css_src = read(File.join(ROOT, "assets", "css", "dot.css")).to_s
band_problems = A11yRules.band_contrast_problems(dot_css_src)
check(failures, "every color set's band text reaches #{A11yRules::MIN_RATIO}:1 and every category dot #{A11yRules::MIN_GRAPHIC_RATIO}:1 on white") do
  band_problems.empty?
end
band_problems.each { |problem| puts "       ^ #{problem}" }
css_set_ids = A11yRules.band_color_sets(dot_css_src).keys.sort
color_js = read(File.join(ROOT, "assets", "js", "color-sets.js")).to_s
js_set_ids = color_js.scan(/\{ id: '([a-z]+)', label:/).flatten.sort
check(failures, "the switcher's sets #{js_set_ids.inspect} are the stylesheet's #{css_set_ids.inspect}, four of them") do
  js_set_ids == css_set_ids && css_set_ids.size == 4
end
# The first statement after the IIFE opens is the host gate: nothing runs on jodidaniel.com.
gate_line = "if (!/^preview-[a-z0-9-]+\\.jodidaniel\\.com$/.test(host) && host !== 'localhost' && host !== '127.0.0.1') { return; }"
check(failures, "assets/js/color-sets.js returns before doing anything unless the host is a preview or local one") do
  body = color_js.sub(%r{\A/\*.*?\*/}m, "").strip
  body.start_with?("(function () {\n    var host = window.location.hostname;\n    #{gate_line}")
end

puts "== headings: each media page's h1 is its item title; the home page keeps the site name =="
# F4 (UX r5): the media layout's only h1 used to be the site name, so a screen-reader heading list
# gave every item page the same h1. Now the item title is the h1 and the site name is a banner link.
# The built home page keeps the site name as its h1 (and the coming-soon shell too).
check(failures, "built home page has exactly one h1, the site name (#{header_name.inspect})") do
  h1s = A11yRules.find_all(A11yRules.parse_html(home_html.to_s), "h1")
  h1s.size == 1 && A11yRules.decoded_text_of(h1s.first[:node]).strip == header_name
end
if a11y_open
  media_src.each do |src|
    slug = File.basename(src, ".md")
    html = read(MediaRules.page_path(SITE, src, media_front_matter(src)))
    title = (media_front_matter(src) || {})["title"]
    problems = html ? A11yRules.media_heading_problems(html, title) : ["page not built"]
    check(failures, "built #{slug} item page: its one h1 is the item title, in <main>") { problems.empty? }
    problems.each { |problem| puts "       ^ #{problem}" }
  end
else
  gate_hidden(failures, "the media pages' item-title h1 checks")
end

puts "== editor-facing admin copy stays out of developer vocabulary =="
# Every word an editor reads in /admin comes from this seam, and the premise of
# this site (AGENTS.md, "Keep every visible string /admin-editable") is that its
# owner maintains it with no developer standing by. Copy that names an internal
# key (`site_live`), states a code comparison (`= false`), or reaches for
# developer vocabulary ("gating", "boolean") tells her nothing she can act on --
# and nothing else fails when it drifts back, because Decap renders whatever
# string it is handed. Both assertions below were RED on the seam as it stood --
# "Site Live (controls gating)" and "Settings & Gating" on the vocabulary one,
# "Coming Soon (shown when site_live = false)" and its footer sibling on both.
#
# Scope is deliberately narrow, so this stays a lint and not a style opinion: an
# internal key is a snake_case token (never natural English), and the vocabulary
# list holds only words that carry no meaning for a non-technical owner. Plain
# words she already meets in Decap's own chrome are NOT on it.
editor_copy = []
collect_copy = lambda do |node|
  case node
  when Hash
    node.each do |k, v|
      editor_copy << [k, v] if %w[label hint].include?(k) && v.is_a?(String)
      # `pattern: ["<regex>", "<message shown on a bad value>"]` -- element 1 is
      # editor-facing copy too, and parsing (rather than scanning lines) is what
      # lets this tell it apart from the regex sitting beside it.
      editor_copy << ["pattern message", v[1]] if k == "pattern" && v.is_a?(Array) && v[1].is_a?(String)
      collect_copy.call(v)
    end
  when Array
    node.each { |v| collect_copy.call(v) }
  end
end
collect_copy.call(seam_yaml)
# The site's `$ref` leaves shared PDF labels and hints out of the source seam.
# Include the three resolved fields from the rendered config so centralized
# platform copy stays under the same editor-language guard.
%w[pdf_archive_file pdf_public pdf_label].each do |name|
  collect_copy.call(media_admin_fields[name])
end

# Guard the denominator: an empty or mis-parsed seam would make both checks
# below pass over nothing at all.
check(failures, "admin seam yields editor-facing copy to check (#{editor_copy.size} strings)") do
  editor_copy.size > 50
end

internal_key = /\b[a-z]+(?:_[a-z]+)+\b|=\s*(?:true|false)\b/
key_offenders = editor_copy.select { |(_, text)| text =~ internal_key }
check(failures, "no admin label/hint/validation message names an internal key or a code comparison") do
  key_offenders.empty?
end
key_offenders.each { |(kind, text)| puts "       ^ #{kind}: #{text}" }

jargon = /\b(?:gating|gated|boolean|front[- ]matter|yaml|repo|repository|commit|permalink|slug|widget|true|false|null|nil)\b/i
jargon_offenders = editor_copy.select { |(_, text)| text =~ jargon }
check(failures, "no admin label/hint/validation message uses developer vocabulary") do
  jargon_offenders.empty?
end
jargon_offenders.each { |(kind, text)| puts "       ^ #{kind}: #{text}" }

# "Publish" and "Draft" each mean ONE thing in /admin (cms-platform#1177):
# Publish is the button, Draft is saved changes not yet published, and the
# Hidden switch is shown/hidden. The owner read the button and the
# switch as the same action while "draft" named a switched-off item and
# "publish" named the PDF switch. The platform runs the same two rules on its
# own YAML (e2e/publish-words-lint.test.js); this runs them on the seam plus
# the resolved PDF fields.
publish_offenders = []
draft_offenders = []
walk_fields = lambda do |node|
  case node
  when Hash
    is_field = node["name"].is_a?(String) && node["widget"].is_a?(String)
    if is_field && node["label"].is_a?(String) && node["label"] =~ /publish/i && node["name"] != "publish_date"
      publish_offenders << "#{node["name"]}: #{node["label"]}"
    end
    if is_field && node["name"] == "published"
      %w[label hint].each { |k| draft_offenders << "published #{k}: #{node[k]}" if node[k].is_a?(String) && node[k] =~ /draft/i }
    end
    Array(node["view_filters"]).each do |vf|
      next unless vf.is_a?(Hash) && vf["label"].is_a?(String)
      publish_offenders << "list filter: #{vf["label"]}" if vf["label"] =~ /publish/i
      draft_offenders << "list filter: #{vf["label"]}" if vf["field"] == "published" && vf["label"] =~ /draft/i
    end
    if node["summary"].is_a?(String)
      node["summary"].scan(/\{\{[^}]*\}\}/).each do |clause|
        draft_offenders << "summary: #{clause}" if clause =~ /\bpublished\b/ && clause =~ /draft/i
      end
    end
    node.each_value { |v| walk_fields.call(v) }
  when Array
    node.each { |v| walk_fields.call(v) }
  end
end
walk_fields.call(seam_yaml)
%w[pdf_archive_file pdf_public pdf_label].each { |name| walk_fields.call(media_admin_fields[name]) }
check(failures, "no admin field label says \"publish\" except Publish Date (the button owns the word)") do
  publish_offenders.empty?
end
publish_offenders.each { |text| puts "       ^ #{text}" }
check(failures, "no Hidden switch label, hint, filter or summary says \"draft\" (draft means unpublished changes)") do
  draft_offenders.empty?
end
draft_offenders.each { |text| puts "       ^ #{text}" }

# ---------------------------------------------------------------------------
# Share titles + Person data (audit #4/#5). The Person facts, the share titles
# and the media pages' schema only exist once coming-soon mode is off (coming-soon-off pass);
# the committed pass, while coming-soon mode is on, checks that none of it leaks.
# ---------------------------------------------------------------------------
puts "== share titles + structured data =="
site_url = (YAML.safe_load(read(File.join(ROOT, "_config.yml"))) || {})["url"].to_s
person_name = (YAML.safe_load(read(File.join(ROOT, "_data", "header.yml"))) || {})["name"].to_s
author_name = ((YAML.safe_load(read(File.join(ROOT, "_config.yml"))) || {})["author"] || {})["name"].to_s

# Every <meta> (property|name => [content, ...]) in a page's <head>, so a
# duplicate is visible rather than the first one silently winning.
def head_metas(html)
  head = html.to_s[%r{<head>.*?</head>}m].to_s
  head.scan(/<meta\s+([^>]*?)\s*\/?>/m).each_with_object(Hash.new { |h, k| h[k] = [] }) do |(attrs), acc|
    key = attrs[/(?:property|name)="([^"]+)"/, 1]
    acc[key] << attrs[/content="([^"]*)"/, 1] if key
  end
end

def ld_json_blocks(html)
  html.to_s.scan(%r{<script type="application/ld\+json">(.*?)</script>}m).flatten.map { |raw| JSON.parse(raw) }
end

home_share_html = read(File.join(SITE, "index.html"))
home_metas = head_metas(home_share_html)
settings_src = YAML.safe_load(read(File.join(ROOT, "_data", "settings.yml"))) || {}
# The link-preview picture (Site Settings `share.image`): on the open site every
# home and media page carries it, as a large card with its description; while
# in coming-soon mode, none does (the default card holds her headshot, not cleared for the
# coming-soon page). Expected values come from the data file, so an /admin
# change of picture or description moves the expectation with it.
share_src = settings_src["share"].is_a?(Hash) ? settings_src["share"] : {}
share_path = share_src["image"].to_s
share_alt = share_src["image_alt"].to_s.strip
share_set = share_path.start_with?("/") && !share_path.include?("..") && File.file?(File.join(ROOT, share_path))
share_url = "#{site_url}#{share_path}"
share_metas_ok = lambda do |metas|
  next !metas.key?("og:image") && !metas.key?("twitter:image") unless share_set

  metas["og:image"] == [share_url] && metas["twitter:image"] == [share_url] &&
    metas["twitter:card"] == ["summary_large_image"] &&
    (share_alt.empty? ? !metas.key?("og:image:alt") : metas["og:image:alt"] == [share_alt])
end
media_share_pages = Dir[File.join(SITE, "media", "*", "index.html")].sort
if settings_src["site_live"] == true
  check(failures, "share image #{share_path.inspect} is a file in the built site") { !share_set || File.file?(File.join(SITE, share_path)) }
  check(failures, "home page link preview uses the Site Settings picture (#{share_set ? share_url : "none set"}): #{home_metas.values_at("og:image", "twitter:card").inspect}") do
    share_metas_ok.call(home_metas)
  end
  media_share_pages.each do |f|
    slug = File.basename(File.dirname(f))
    metas = head_metas(read(f))
    check(failures, "media/#{slug}: link preview uses the Site Settings picture (#{share_set ? share_url : "none set"})") do
      share_metas_ok.call(metas) && (share_set || metas["twitter:card"] == ["summary"])
    end
  end
else
  check(failures, "coming-soon home page sets no og:image or twitter:image (no headshot before sign-off)") do
    !home_metas.key?("og:image") && !home_metas.key?("twitter:image") &&
      (share_path.empty? || !home_share_html.to_s.include?(share_path))
  end
  media_share_pages.each do |f|
    slug = File.basename(File.dirname(f))
    metas = head_metas(read(f))
    check(failures, "coming-soon media/#{slug}: sets no og:image or twitter:image") { !metas.key?("og:image") && !metas.key?("twitter:image") }
  end
end
if settings_src["site_live"] == true
  # --- coming-soon mode off: Person on the home page ---------------------------------
  # The share title leads with her name (a bare role title read as a slogan with
  # no one attached). Exactly one of each: a failed prefix replace would leave the
  # bare title, a double insert would repeat the name.
  %w[og:title twitter:title].each do |key|
    check(failures, "home #{key} is one value and leads with #{person_name.inspect}: #{home_metas[key].inspect}") do
      home_metas[key].size == 1 && home_metas[key].first.start_with?(person_name) &&
        !home_metas[key].first.start_with?("#{person_name} | #{person_name}")
    end
  end

  home_ld = ld_json_blocks(home_share_html)
  persons = home_ld.select { |b| b["@type"] == "Person" }
  check(failures, "home page emits exactly one top-level Person (JSON-LD), got #{persons.size}") { persons.size == 1 }
  person = persons.first || {}
  want = PersonRules.expected(ROOT)
  got = PersonRules.observed(person)
  check(failures, "Person name is #{person_name.inspect} and url is the site root") do
    person["name"] == person_name && person["url"] == "#{site_url}/"
  end
  # One comparison per field, derived from the source files (scripts/person_rules.rb),
  # so an /admin edit (a changed Contact link, "present" in any case, no current
  # job) moves the expectation with it instead of tripping a hardcoded fact.
  %w[jobTitle worksFor alumniOf knowsAbout sameAs alternateName].each do |field|
    check(failures, "Person #{field} matches the source content: want #{want[field].inspect}, got #{got[field].inspect}") do
      got[field] == want[field]
    end
  end
  check(failures, "Person sameAs entries are all https") { person["sameAs"].to_a.all? { |u| u.start_with?("https://") } }
  check(failures, "the Person script holds no raw '<' (so no value can close the script tag)") do
    home_share_html.scan(%r{<script type="application/ld\+json">(.*?)</script>}m).flatten.none? { |raw| raw.include?("<") }
  end

  # --- coming-soon mode off: media pages are WebPages, not her blog posts ---------------
  media_pages = Dir[File.join(SITE, "media", "*", "index.html")].sort
  check(failures, "coming-soon-off build has media pages to check (#{media_pages.size})") { media_pages.size > 0 }
  descs = []
  media_pages.each do |f|
    slug = File.basename(File.dirname(f))
    html = read(f)
    blocks = ld_json_blocks(html)
    metas = head_metas(html)
    descs << metas["description"].first
    check(failures, "media/#{slug}: schema is one WebPage with no BlogPosting, datePublished or author") do
      blocks.size == 1 && blocks.first["@type"] == "WebPage" &&
        !html.include?("BlogPosting") && !html.include?("datePublished") && !blocks.first.key?("author")
    end
    # {% seo %} ran smartify on these titles, so a contraction showed a curly
    # apostrophe in the tab and the share titles; the hand-written head has to keep that.
    source_title = (media_front_matter(File.join(ROOT, "_media", "#{slug}.md")) || {})["title"].to_s.gsub(/\s+/, " ").strip
    unless source_title.empty?
      want_title = source_title.gsub(/(?<=\w)'(?=\w)/, "\u2019")
      tab_title = CGI.unescapeHTML(html[%r{<title>(.*?)</title>}m, 1].to_s)
      shown = [tab_title.sub(/ \| [^|]*\z/, ""), CGI.unescapeHTML(metas["og:title"].first.to_s), CGI.unescapeHTML(metas["twitter:title"].first.to_s)]
      check(failures, "media/#{slug}: tab, og and twitter titles keep smart apostrophes: want #{want_title.inspect}, got #{shown.inspect}") do
        if source_title.include?('"')
          shown.none? { |t| t.include?("'") || t.include?('"') }
        else
          shown.all? { |t| t == want_title }
        end
      end
    end
    check(failures, "media/#{slug}: not typed as an article (og:type website, no article:published_time)") do
      metas["og:type"] == ["website"] && !metas.key?("article:published_time")
    end
    check(failures, "media/#{slug}: keeps og:locale and the author meta the tag used to emit") do
      metas["og:locale"] == ["en_US"] && metas["author"] == [author_name]
    end
  end
  check(failures, "every media page has its own description (not one site-wide string)") do
    descs.size == descs.uniq.size && descs.none? { |d| d.to_s.empty? }
  end
else
  # --- coming-soon mode on: no bio fact ----------------------------------------------------
  check(failures, "coming-soon home page serves NO Person data and no job title (no claim before sign-off)") do
    html = home_share_html.to_s
    ld_json_blocks(html).empty? && !html.include?("jobTitle") && !html.include?("Wilson Sonsini")
  end
end

# The tab title and meta description on the built home page come from
# _data/settings.yml `seo:` (applied by _plugins/site_meta_from_settings.rb), so
# an /admin edit reaches the page. In coming-soon mode: the site name plus the coming-soon
# description. Open: "<launch title> | <site name>" plus the launch description.
# Compared against the data file itself, so editing the copy never breaks this --
# only a wiring break (a hardcoded literal, a dead plugin) does. A BLANK field
# expects what its /admin hint promises: a blank site name falls back to
# _config.yml's title, a blank launch title leaves the site name alone in the
# tab, and a blank description means no description tag at all.
require "cgi"
seo_data = YAML.safe_load(read(File.join(ROOT, "_data", "settings.yml")))
seo_config = YAML.safe_load(read(File.join(ROOT, "_config.yml")))
seo_home = read(File.join(SITE, "index.html")).to_s
seo_title = seo_home[%r{<title>(.*?)</title>}m, 1]
seo_desc = seo_home[/<meta name="description" content="([^"]*)"/, 1]
filled = ->(value) { value.is_a?(String) && !value.strip.empty? }
site_name = filled.call(seo_data.dig("seo", "site_title")) ? seo_data.dig("seo", "site_title") : seo_config["title"].to_s
# Coming-soon mode is off on the committed build too once `site_live: true` is committed
# (go-live), so the open expectation applies there as well as on the open pass.
if OPEN_PASS || seo_data["site_live"] == true
  launch_title = seo_data.dig("seo", "launch_title")
  expected_title = filled.call(launch_title) ? "#{launch_title} | #{site_name}" : site_name
  expected_desc = seo_data.dig("seo", "launch_description")
else
  expected_title = site_name
  expected_desc = seo_data.dig("coming_soon", "seo_description")
end
check(failures, "home <title> is the /admin-editable value (#{expected_title.inspect})") do
  !expected_title.empty? && seo_title == CGI.escapeHTML(expected_title)
end
check(failures, "home meta description is the /admin-editable value (blank means no tag)") do
  if filled.call(expected_desc)
    seo_desc == CGI.escapeHTML(expected_desc)
  else
    seo_desc.nil?
  end
end

if OPEN_PASS
  puts
  puts "#{STATS[:executed]} assertion(s) executed on the coming-soon-off build."
  if failures.empty?
    puts "All coming-soon-off assertions passed."
    exit 0
  end
  puts "#{failures.size} coming-soon-off assertion(s) FAILED:"
  failures.each { |f| puts "  - #{f}" }
  exit 1
end

committed_executed = STATS[:executed]
puts
puts "#{committed_executed} assertion(s) executed on the committed build."

# ---------------------------------------------------------------------------
# The coming-soon-off pass (issue #306). See the header comment for the design.
# ---------------------------------------------------------------------------

# What goes into the disposable copy is an ALLOWLIST, never "everything except":
# the files `git ls-files` reports, nothing else. A checkout carries local-only
# content git ignores (the OAuth proxy's real credentials in
# infrastructure/site-params.env, .cms-platform, .jodidaniel-real-content,
# e2e/node_modules), and an exclude list would copy whatever it forgot to name
# into /tmp. Without git metadata (a tarball checkout) there is no list to ask,
# so the fallback walks the tree and refuses the local-only names below.
#
# Build output and caches, installed gems (Bundler still resolves them from
# REPO_ROOT, where the build is launched), local agent state and `.git` are
# never copied either, so the copy is not a repository and nothing run in it can
# reach `origin`.
OPEN_COPY_SKIP = %w[.git _site .jekyll-cache .sass-cache .bundle vendor node_modules .claude].freeze
# Fallback only: names and shapes that hold local-only or credential content.
OPEN_COPY_LOCAL_ONLY = %w[infrastructure .cms-platform .jodidaniel-real-content e2e].freeze
# `article_url` is optional. Two entries without one: with no PDF the home row is
# plain text; with a public PDF it still links to its own page (MediaRules.home_href).
NO_LINK_FIXTURES = [
  ["#{PDF_FIXTURE_PREFIX}no-link", nil, false],
  ["#{PDF_FIXTURE_PREFIX}no-link-pdf", "verifier-fixture-no-link.pdf", true],
].freeze

# Paths, relative to REPO_ROOT, to copy: nil when there is no usable git
# metadata. Argument array and NUL-delimited output, so no shell string and no
# name can be misread.
def tracked_paths
  return nil unless File.exist?(File.join(REPO_ROOT, ".git"))

  out = IO.popen(["git", "-C", REPO_ROOT, "ls-files", "-z"], err: File::NULL, &:read)
  return nil unless $?.success?

  out.force_encoding("UTF-8").split("\0").reject(&:empty?)
rescue SystemCallError
  nil
end

def walked_paths
  Dir.glob("**/*", File::FNM_DOTMATCH, base: REPO_ROOT).select do |rel|
    segs = rel.split("/")
    base = segs.last
    next false if base == "." || segs.include?("..")
    next false if segs.any? { |seg| OPEN_COPY_SKIP.include?(seg) || OPEN_COPY_LOCAL_ONLY.include?(seg) }
    next false if base.start_with?(".env") || base.end_with?(".env")

    File.file?(File.join(REPO_ROOT, rel)) || File.symlink?(File.join(REPO_ROOT, rel))
  end
end

# Copy the source tree into `tmp`. Returns the relative paths copied and the
# listing mode, for the assertion that the copy holds nothing else.
def copy_source_tree(tmp)
  tracked = tracked_paths
  paths = tracked || walked_paths
  paths.each do |rel|
    next if OPEN_COPY_SKIP.include?(rel.split("/").first)

    src = File.join(REPO_ROOT, rel)
    next unless File.file?(src) # a tracked file deleted in the working tree, or a submodule

    dest = File.join(tmp, rel)
    FileUtils.mkdir_p(File.dirname(dest))
    FileUtils.cp(src, dest)
  end
  [paths, tracked ? :git : :walk]
end

def write_pdf_fixtures(media_dir)
  (PDF_FIXTURES + NO_LINK_FIXTURES).each do |slug, key, pdf_public|
    front_matter = {
      "category" => "Press Coverage",
      "title" => "Verifier fixture #{slug.delete_prefix(PDF_FIXTURE_PREFIX)}",
      "source" => "Synthetic entry",
      # One shared date, so the built-order check also pins that items with
      # the same date are listed by file name (cms-platform#1178). A Date, so
      # YAML.dump writes it unquoted as the /admin date picker does, and every
      # front-matter parse in the coming-soon-off pass meets one (cms-platform#1068).
      "sort_date" => Date.new(2026, 10, 1),
      "article_url" => "https://example.com/#{slug}",
      "pdf_archive_file" => key,
      "pdf_public" => pdf_public,
    }
    if NO_LINK_FIXTURES.any? { |fixture_slug, _, _| fixture_slug == slug }
      front_matter.delete("article_url") # Decap writes no key for a blank field
      front_matter.delete("pdf_archive_file") if key.nil?
    end
    File.write(File.join(media_dir, "#{slug}.md"), "#{YAML.dump(front_matter)}---\n", encoding: "utf-8")
  end
end

# Stand in for the deploy's publish-opted-in-pdfs.sh, which copies an opted-in
# object out of the private archive to exactly this path. EVERY `pdf_public:
# true` entry in the copy's `_media` gets a file -- the real ones as well as the
# fixtures -- provided the deploy would accept its name (DEPLOY_PDF_KEY_RE, no
# `..`). CI cannot read the private archive, so whether the object exists is the
# deploy's check, which fails loudly; staging here keeps a legitimately ticked
# real entry from turning the required check red for a file only the deploy can
# see. A name the deploy would refuse gets nothing, and the committed pass's
# name check reports it.
def stage_published_pdfs(media_dir, site)
  dir = File.join(site, "media-pdfs")
  FileUtils.mkdir_p(dir)
  Dir.glob(File.join(media_dir, "*.md")).sort.each do |entry|
    front = media_front_matter(entry)
    next unless front && front["pdf_public"] == true

    key = front["pdf_archive_file"].to_s.strip
    next unless deploy_accepts_pdf_key?(key)

    File.write(File.join(dir, key), "verifier stand-in, not a real PDF\n")
  end
end

puts
puts "== coming-soon-off pass: the same assertions on a disposable build with site_live forced on =="
settings_path = File.join(REPO_ROOT, "_data", "settings.yml")
settings_before = File.binread(settings_path)
open_built = false
open_passed = false
copied_paths = []
copy_mode = nil
stray_in_copy = []
Dir.mktmpdir("verify-coming-soon-off-") do |tmp|
  copied_paths, copy_mode = copy_source_tree(tmp)
  # Prove the allowlist held, from what is actually on disk: every file in the
  # copy must be one that was meant to go in (before the fixtures, settings edit
  # and build add their own).
  on_disk = Dir.glob("**/*", File::FNM_DOTMATCH, base: tmp).select { |rel| File.file?(File.join(tmp, rel)) }
  stray_in_copy = on_disk - copied_paths
  if copy_mode == :walk
    stray_in_copy += on_disk.select do |rel|
      rel.split("/").first == "infrastructure" || File.basename(rel).end_with?(".env")
    end
  end

  copy_settings = File.join(tmp, "_data", "settings.yml")
  settings = YAML.safe_load(File.read(copy_settings, encoding: "utf-8")) || {}
  settings["site_live"] = true
  File.write(copy_settings, YAML.dump(settings), encoding: "utf-8")

  write_pdf_fixtures(File.join(tmp, "_media"))

  site = File.join(tmp, "_site")
  $stdout.flush
  # JEKYLL_ENV=production, as the deploy builds it: the coming-soon-off build stands
  # in for what launch would ship.
  open_built = system({ "JEKYLL_ENV" => "production" },
                      "bundle", "exec", "jekyll", "build", "--quiet", "--source", tmp, "--destination", site,
                      chdir: REPO_ROOT)
  if open_built
    stage_published_pdfs(File.join(tmp, "_media"), site)
    $stdout.flush
    open_passed = system(RbConfig.ruby, File.expand_path(__FILE__), "--open-pass", tmp, site)
  end
end
puts
puts "#### back in the committed pass"
check(failures, "coming-soon-off copy holds only tracked source files (#{copy_mode == :git ? 'git ls-files' : 'no git metadata, so a walk without infrastructure/ or *.env'}; #{copied_paths.size} paths), no local-only content") do
  stray_in_copy.empty?
end
stray_in_copy.first(5).each { |f| puts "       unexpected in the copy: #{f}" }
check(failures, "coming-soon-off build succeeds (bundle exec jekyll build on the disposable copy)") { open_built }
check(failures, "coming-soon-off pass: every assertion passed (its output is above)") { open_passed } if open_built
check(failures, "_data/settings.yml is unchanged by the coming-soon-off pass (the committed site_live stays as is)") do
  File.binread(settings_path) == settings_before
end

puts
if failures.empty?
  puts "All build-artifact assertions passed (committed build and coming-soon-off build)."
  exit 0
else
  puts "#{failures.size} assertion(s) FAILED:"
  failures.each { |f| puts "  - #{f}" }
  exit 1
end
