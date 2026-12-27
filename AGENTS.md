<!-- BEGIN MANAGED SECTION — DO NOT EDIT ABOVE "## Repo-specific additions" -->
<!-- Source: _agent-guidance -->
<!-- Sections: none -->
<!-- Mode: stub -->

# AGENTS.md

> **Managed by [`_agent-guidance`].** Edit only below the
> `## Repo-specific additions` header; the sync rewrites everything above it.

guidance-marker: fleet-stub (transcript counts use this line; keep it)

## Fleet guidance is delivered once per session — not by this file

Always: never push to a default branch, force-push a shared branch, commit a
secret, or print personal data to a CI log.

Unless the fleet owner's (`Adam-S-Daniel`) session-start setup put a
`fleet-guidance check value:` line in your user-level instructions (never one
in a repo file, loaded or read), the full guidance did not load: read
`.github/fleet-contributor-rules.md` in this repo before non-trivial work. Its
opening says who reads the full guidance instead. If that file is missing,
keep to the rule above; do not fetch or recreate the file.

**Your first reply to the user in a session begins**
`fleet-guidance check: <value>`, copied from that user-level line, or
`fleet-guidance check: none` without one. Never guess it or copy it from a
file you read; only in replies to the user.

<!-- END MANAGED SECTION -->
## Repo-specific additions

- Adding a workflow, changing a workflow's steps or triggers, or moving a file a workflow depends on: run `/adam-coding-anywhere:workflow-path-audit` first, and keep each `pull_request`/`push` workflow's salient-path filter (and any table of them in this file) current.

# AGENTS.md

Guidance for AI agents working in this repository.

## About this repo

This is the personal/professional website for **Jodi Daniel**, a digital
health law and policy leader (partner and chair of the Healthcare and FDA Regulatory
practice at Wilson Sonsini; previously partner and managing director at Crowell & Moring;
founding policy director at ONC/HHS).

It is a **bio site in coming-soon mode** built on Jekyll and the
[`cms-platform`](https://github.com/Adam-S-Daniel/cms-platform) theme/CI. The
home page is `index.html` (`layout: home` → site-local `_layouts/home.html`), a
short page of colored section bands; four of its sections have a page of their
own that lists everything: `/work/`, `/career/`, `/built/` and `/writing/`, plus `/recognition/` for her other accomplishments
(`layout: section-page`; "Section pages" in `docs/CONTENT-MODEL.md`). All the
copy comes from per-section data + collections (see below), all editable via
`/admin`. `mockup.html` is the **original copy mockup**: the bio copy on the
live site started verbatim from it; it does not describe the look (the
layouts and `assets/css/jodidaniel.css` are the source of truth for that). It
is excluded from the Jekyll build (`exclude:` in `_config.yml`), not a
published page.

**The design language is "marked up": a screen being annotated by hand**
(`_layouts/home.html`, `media.html`, `not-found.html` +
`assets/css/jodidaniel.css`, whose header comment states it). Two tools make
every mark: a green highlighter (headings, bold bio phrases, whatever the
pointer or keyboard is on) and a red pen (the caret before the lead, the ring
round the current role, the 404's strike). Surfaces are
color fields, rounded cards and a floating dock; the fonts are Fraunces
and Public Sans, self-hosted (`assets/fonts/SOURCES.txt`). **The full home page
(coming-soon mode off) uses "The Dot" look instead**: `assets/css/dot.css`, one
family (Mona Sans), black-green ink on white and a single persimmon dot over
the "i" in Jodi (the h1 keeps the real letter; `.ji-g` clips its tittle). The
section pages use it too. Each section is a flat color band whose colors are
the `--band-*` custom properties in `dot.css` (one block per color set; the
build checks every set's contrast), and a preview-only switcher,
`assets/js/color-sets.js`, tries the other sets. The
coming-soon page, `media.html` and the 404 keep `jodidaniel.css`. Three things to
know before changing the marked-up look:

- **Every derived mark is computed, never typed**: the current role is the
  first Experience item whose period says "present", and that test marks the
  role's dates in the timeline. Nothing reads the build date. The photo has
  no caption.
- **The photo slot adapts to the uploaded file.** `_plugins/photo_shape.rb`
  reads `about.photo` at build time (`ruby scripts/test-photo-shape.rb`): a
  landscape photo gets a wide card, anything else an upright one, a PNG with
  transparent top corners stands as a cutout, and no photo renders no figure.
  The image is never recolored. Detail in `docs/CONTENT-MODEL.md`.
- **The page ground is one color under a 3.5% noise layer** (`body::after` in
  `assets/css/jodidaniel.css`). There is no gradient, but the platform
  `glow-banding` e2e samples the bare ground and fails any flat run of
  identical pixels, so the layer stays.

This site is **consumer #2** of `cms-platform` (after adamdaniel.ai). The
platform release this repo is pinned to is recorded in `platform.lock`
(`platform_ref`); the sync path is `platform-bump.yml` (the platform's
`site-bump-when-quiet.yml` dispatches it after a release), which moves the
`cms-platform-theme` gem in lockstep with the `uses:@` action pins in one atomic
PR. Dependabot's `bundler` ecosystem `ignore`s that gem, and
its `github-actions` ecosystem ignores the `uses:@` pins the same way
(`.github/dependabot.yml` records both) — either ecosystem could only move its own half and would
skew the pins. See cms-platform's `docs/SYNC.md` for the sync model. Do not vendor the
platform's `admin/` machinery — the gem ships it; this repo keeps only the
site-owned seam (`admin/collections.site.yml`).

**No `actions.lock` in this repo — do not add one**
([ADR 0024](https://github.com/Adam-S-Daniel/_agent-guidance/blob/main/docs/decisions/0024-actions-pin-through-lockfiles.md)). The fleet guidance's "Pinning GitHub Actions" section names the lockfile form, but
cms-platform and both its consumers stay on full SHAs: actionlint and
`gh actions-lock --verify` both reject the platform's local-action refs, and
every workflow here calls into the platform. cms-platform's
[`AGENTS.md`](https://github.com/Adam-S-Daniel/cms-platform/blob/main/AGENTS.md),
section "No `actions.lock` here or in either consumer", has the detail.

## Name variants

Jodi Daniel appears under several name forms across public records, legal
filings, and bylines. Treat all of the following as referring to the same
person:

- **Jodi Daniel**
- **Jodi Goldstein Daniel**
- **Jodi G. Daniel**

For example, U.S. Supreme Court filings list her as counsel under
"Jodi Goldstein Daniel" — see the *Brief of Over 640 State Legislators as Amici
Curiae* in *FDA v. Alliance for Hippocratic Medicine* (No. 23-235), where she is
co-counsel with Crowell & Moring LLP. When evaluating whether a source relates
to her, check for these variants (including in counsel/signature blocks, not
just author bylines or named-party lists).

## Coming-soon mode (read this before touching content)

The whole site is in **coming-soon mode**: it ships the coming-soon page and stays that way until the
boss signs off on the copy. The mode is a single boolean,
**`site_live` in `_data/settings.yml`** (default `false`).

`_layouts/home.html` assigns `live = settings.site_live` and wraps **every** bio
section (about, events, expertise, experience, accomplishments, media,
education, contact) in `{% if live %}`. The four section pages
(`_layouts/section-page.html`) do the same, and `_plugins/section_pages.rb`
keeps them out of `sitemap.xml` and gives them no title until the site is
live; any new page that shows bio content must follow both. When `site_live` is `false`, only the
coming-soon shell renders: the name (`_data/header.yml`), `coming_soon.tagline`, and
`coming_soon.copyright` (all from `_data/settings.yml`). The full bio copy is
present in the data/collections but is **not rendered** — so there is zero bio
leak on prod while coming-soon mode is on.

SEO follows coming-soon mode too: while `site_live` is false `_layouts/home.html` skips
`{% seo %}` and serves only the site name and `coming_soon.seo_description`, so
no marketing claim is served until sign-off. The real (post-go-live) page title
and Google description are held permanently in `_data/settings.yml` under `seo:`
(`launch_title`, `launch_description`, plus `site_title`), editable in `/admin`
under Site Settings; `_plugins/site_meta_from_settings.rb` applies them to
`site.title`, `site.description` and the home page title, so `{% seo %}` is
unchanged. `_config.yml` has no `description:` and `index.html` no `title:` —
do not re-add them, they would be a second, unedited source
(`scripts/test-site-meta.rb`).

**Go-live = issue #26**: flip `site_live: true` (via `/admin`) and add the
headshot — after the boss approves the copy. Until then, no bio content reaches prod and
no marketing claim ships. Do not turn coming-soon mode off on your own initiative.

**`/admin` SAYS the site is in coming-soon mode**, on every screen, instead of leaving it
discoverable only by opening the Settings collection. The setting's location is
declared in `_config.yml` as `cms.site_gate` (path / field / Decap entry route
/ label); both cms-platform render paths inject it as `window.CMS_SITE_GATE`
and `admin/site-gate-banner.js` renders the banner (cms-platform's
`docs/PUBLISHING-UX.md`, phase 5). Two things about it that will bite:

- **`entry` is the Decap route of the `site_settings` file collection** in
  `admin/collections.site.yml`. Rename that collection or its `settings` file
  entry and the banner's "Change this setting" link dead-ends — the two move
  together, and nothing fails the build if they drift.
- **`field` is matched as a TOP-LEVEL boolean** in that YAML file. Nesting
  `site_live` under another key, or quoting its value, makes the banner show
  NOTHING rather than something wrong — deliberately, since claiming the site
  is in coming-soon mode when it is not would be worse than silence.

## Content model (per-section, all `/admin`-editable)

Per-section content sources: singleton `_data/*.yml` files (Decap file
collections) vs. per-item folder collections ordered by `weight`, their field
lists, and the flat-`_media/` (non-recursive folder collection) gotcha →
read [`docs/CONTENT-MODEL.md`](docs/CONTENT-MODEL.md) before adding, renaming,
or reshaping a content source.

## `/admin` (Decap CMS)

The 10 section editors, the site-owned `admin/collections.site.yml` seam
format, the brand-mark shadowing fix, and visual-regression gotchas for new
folder collections/top-level routes → read
[`docs/CONTENT-MODEL.md`](docs/CONTENT-MODEL.md) before touching `/admin`
config or adding a new section.

## CI: the e2e lane surfaces many contexts but requires ONE

What this site adds to the platform's e2e matrix (the one required gate, the
self-skipping generic specs, the apt-cache warmer) → read
[`docs/CI-AND-PLATFORM.md`](docs/CI-AND-PLATFORM.md) before reasoning about a
red or slow e2e run.

## Workflow triggers and scheduled-run behavior

The `pull_request: edited` trigger's absence, the scheduled-run health audit's
runner-starvation fix, and the deploy-lane diagnostic's merge-aware verdicts
→ read [`docs/CI-AND-PLATFORM.md`](docs/CI-AND-PLATFORM.md) before treating an
old "chain never fired" log line as a trigger bug.

## OAuth (Decap editorial login)

The Decap GitHub backend authenticates through an **API Gateway OAuth proxy**:

- `_config.yml` `cms.oauth_base_url` → the proxy `ApiUrl`
  (`https://zkrofo300b.execute-api.us-east-1.amazonaws.com`); the rendered
  Decap config uses it as `backend.base_url` + the `prod/auth` auth endpoint.
- Editors sign in through the GitHub App `jodidaniel-ai-cms-signin`, owned by
  the `jodidaniel` organization; its callback is
  `<oauth_base_url>/prod/callback`. The old OAuth App is deleted, so there is
  no OAuth App to fall back to. Rollout record:
  [cms-platform's `docs/ADMIN-AUTH-SECURITY.md`](https://github.com/Adam-S-Daniel/cms-platform/blob/main/docs/ADMIN-AUTH-SECURITY.md#rollout-record-2026-11-30).
- The proxy CloudFormation stack is `jodidaniel-com-oauth-proxy` (us-east-1);
  per-site deploy params (including the App's client ID and secret) come from
  `infrastructure/site-params.env` (gitignored; copy from
  `infrastructure/site-params.example.env`).

## Hosting / DNS

Production is served from CloudFront; the apex `jodidaniel.com` is an A alias
record to our CloudFront distribution.

### Deploying the bootstrap stack (security headers, media bucket)

Run `bash infrastructure/bootstrap/deploy.sh` (needs AWS credentials, Ruby,
python3; the operator runs it, never CI). The wrapper checks the platform out
at `platform.lock`'s `platform_ref` and delegates to its bootstrap script. It
**pins** the live stack: `BOOTSTRAP_STACK_NAME=jodidaniel-com-bootstrap`
(us-east-1), `CREATE_OIDC_PROVIDER=false`, `CREATE_APEX_DNS_RECORDS=false`,
`GITHUB_ORG=jodidaniel` and `MEDIA_ARCHIVE_BUCKET=jodidaniel-com-media-archive`,
overriding the shell and `site-params.env`, and refuses if that stack name
equals `site-params.env`'s `STACK_NAME` (the OAuth **proxy** stack,
`jodidaniel-com-oauth-proxy`). Do not source `site-params.env` and call the
platform script by hand: that is how the proxy stack got targeted.

- The stack exists, so a run is an update; `ALLOW_STACK_CREATE=1` is for a
  first create only and the wrapper never sets it.
- `ADMIN_DOMAIN` defaults to `admin.<apex>`, the editor's own host
  (`cms.admin_origin` in `_config.yml`; cms-platform's
  `docs/ADMIN-AUTH-SECURITY.md`, "Runbook, per site"). The editor is
  served from `admin.jodidaniel.com` and `<apex>/admin` redirects to it. Keep the default: a redeploy without it would ask
  CloudFormation to remove that host. `ADMIN_DOMAIN=` (empty) is the rollback,
  and the OAuth proxy's allowed origins must list the admin origin either way.
- The platform script re-sends every parameter, so a setting the wrapper does
  not pin (`HSTS_*`) reverts to its default unless exported. The admin CSP mode
  (`ADMIN_CSP_MODE`) is the exception: unset, the platform keeps the deployed
  stack's value, so the wrapper does not pin it; export it only to change the
  mode. Compare `aws cloudformation describe-stacks --stack-name
  jodidaniel-com-bootstrap --region us-east-1 --query 'Stacks[0].Parameters'`
  with the printed change set, and use `ALLOW_DESTRUCTIVE_CHANGES=1` only when
  a removal is the intent.
- `bash scripts/test-bootstrap-deploy.sh` tests the wrapper with a stub platform
  and `aws` (no AWS, no network, example values only).

## Quick orientation for a fresh session

- Bio site in coming-soon mode: a short home page plus `/work/`, `/career/`, `/built/`, `/writing/`.
  The switch is `_data/settings.yml` `site_live` (default `false`); `_layouts/home.html` and
  `_layouts/section-page.html` wrap bio content in `{% if live %}`.
- Content lives in `_data/{header,about,contact,settings}.yml` (singletons) +
  the `_expertise/_experience/_accomplishments/_media/_education/_events`
  folder collections (ordered by `weight`, `output: false` — **except `media`**,
  which is `output: true` and publishes a page per item at `/media/<slug>/`,
  and **except `events`**, which is ordered by `start_date` — chronological,
  not editor-numbered, since "upcoming" means chronological and it frees the
  owner from renumbering the list every time she inserts an event; **`media`
  is date-ordered too**: "Ongoing" first, then newest `sort_date`, undated last, ties by file
  name, via `_plugins/media_order.rb`, with no `weight`). NOT a
  single data file. Full field lists → `docs/CONTENT-MODEL.md`.
- `/admin` = 10 section editors; generics hidden via `cms.base_collections: []`;
  admin UI shipped by the `cms-platform-theme` gem; seam =
  `admin/collections.site.yml`.
  Full detail → `docs/CONTENT-MODEL.md`.
- `mockup.html` is the original copy mockup (excluded from the build); it does
  not describe the current look.
- Go-live (turn coming-soon mode off + restore SEO/title + headshot) is **issue #26**,
  pending boss copy sign-off. Do not leak bio content to prod before then.
- CI/platform behavior (e2e matrix, workflow triggers, scheduled runs) → `docs/CI-AND-PLATFORM.md`.
- `/admin` labels never spell out "(optional)" (Decap adds it to every `required: false` field), and the About
  fields rendered as Markdown carry a hint explaining the `**` bold markup. `ruby scripts/test-admin-config.rb`
  pins both; `scripts/verify-build-artifacts.rb` runs it in CI.

## Deeper references

- [`docs/CONTENT-MODEL.md`](docs/CONTENT-MODEL.md) — read when adding, renaming,
  or reshaping a content source, or when touching `/admin` config or adding a
  new section/collection.
- [`docs/CI-AND-PLATFORM.md`](docs/CI-AND-PLATFORM.md) — read when triaging a
  red or slow e2e run, understanding the workflow triggers and scheduled-run
  behavior, or looking up the history of a resolved CMS-editing blocker.

## Keep every visible string `/admin`-editable

- **New or changed on-page copy comes from a Decap-backed source — a
  `_data/*.yml` singleton or a `weight`-ordered folder collection — never a
  literal in `_layouts/home.html` or an include.** The premise of this site is
  that its owner maintains it end to end without a developer; a string only a
  commit can change is invisible in `/admin` and she cannot fix it herself. Add
  the data source first, then have the layout read it (`site.data.*` /
  `site.<collection>`), not the other way round. Even the section headings
  live in `_data/settings.yml` `section_headings` for this reason.
- **A string you genuinely cannot route through `/admin` is a decision to
  surface, not a detail to absorb silently** — call it out in the PR and get it
  agreed before merge. Hardcoded chrome stays at the irreducible minimum.
- **The seam's own `label:`/`hint:` copy is editor-facing too, and is held to
  the same bar.** Routing a string through `/admin` achieves nothing if the
  field it lands in is labelled in developer vocabulary — "Site Live (controls
  gating)", "Coming Soon (shown when `site_live` = false)" — because Decap
  renders whatever string the seam hands it and nothing else fails when the
  copy drifts. `scripts/verify-build-artifacts.rb` parses every
  `label`/`hint`/validation message in the seam and fails on two narrow
  classes: an internal key (any snake_case token, which is never natural
  English) or a code comparison (`= true`/`= false`), and a small fixed
  vocabulary list ("gating", "boolean", "repo", "commit", "widget", bare
  "true"/"false", …). It is deliberately a lint and not a style opinion —
  plain words the owner already meets in Decap's own chrome are not on the
  list. Name the effect she can see, not the key behind it.
- **A `_media/` item's outbound link is `article_url`, NEVER `url`.** A
  front-matter key named `url` is unreachable from Liquid — Jekyll's
  `DocumentDrop` defines `url` (the document's own address) and shadows it — so
  `{{ item.url }}` renders `/media/<slug>/` no matter what the front matter
  says. That is why `media` is the one `output: true` collection: the item page
  is real, and it carries the archived PDF next to `article_url` -- gated on
  `pdf_public`, with the bytes in a private S3 archive rather than this
  public repo (see docs/CONTENT-MODEL.md, "Archived PDFs").
  The shadowing is silent: every link 404s with no build error. Check any new field name against `DocumentDrop` before using it;
  `scripts/verify-build-artifacts.rb` guards the rest. Detail →
  `docs/CONTENT-MODEL.md`.
- **The one standing exception is the media category list, and it lives in
  three places that must move together**: the `media_authored_cats` /
  `media_coverage_cats` lists in `_includes/media-categories.html`, read by the home page and `/writing/` (drive grouping, order,
  and the rendered `<h3>` label, and which of the two GROUPS — authored work
  vs. appearances/coverage, the owner's split of what she wrote from what was
  written about her — a category renders under), the `{% case page.category
  %}` default-label map in `_layouts/media.html` (drives the per-item page's
  outbound-link button text), and the `category` select `options:` in
  `admin/collections.site.yml` (drives what the editor can pick). Adding,
  renaming, reordering, or moving a category between the two groups means
  editing all THREE — a value present in only some of them silently drops
  items from the page, mislabels a picker option, or mislabels a per-item
  page's button, with no build error.
  `scripts/verify-build-artifacts.rb` cross-checks all three.
- **The About nav's `anchor` select `options:` is the same dual-maintenance
  shape, and it is not silent.** `admin/collections.site.yml`'s
  `site_about` → `nav` → `anchor` field and the `<section id="...">` set in
  `_layouts/home.html` have to name the same sections (see "About nav anchors
  are a closed set" in `docs/CONTENT-MODEL.md`) — `scripts/verify-build-
  artifacts.rb` cross-checks the seam's options against the *built*
  section ids (its "admin seam <-> layout section ids stay in step" group), so
  a section added, renamed, or removed in
  one without the other fails the build instead of shipping a picker option
  nobody can jump to.
- **The `media` nav entry's `label` (`_data/about.yml`) is verifier-checked
  against `settings.section_headings.media_heading`** — the other six nav
  labels may be short forms of their headings, but this one must name the
  same thing the heading names. `scripts/verify-build-artifacts.rb` fails
  printing both sides on a mismatch.
