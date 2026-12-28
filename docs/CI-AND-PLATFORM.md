# CI and Platform

## CI: the e2e lane surfaces many contexts but requires ONE

`e2e-tests.yml` here is a thin caller; the platform reusable fans the suite out
into one informational `e2e / project (<slot>)` job per Playwright project
behind the ONE required `e2e / e2e` gate. How the jobs, workers, shards and apt
cache work, with the measurements, is in the platform's
[`docs/E2E-PARALLELISM.md`](https://github.com/Adam-S-Daniel/cms-platform/blob/main/docs/E2E-PARALLELISM.md).
Two facts are specific to this site:

- Most of those jobs are nearly empty here: `cms.base_collections: []` means
  the generic-collection specs self-skip (the platform's #33 guard registry),
  so a single-page bio runs far fewer tests than a full consumer.
- `warm-e2e-apt-cache.yml` re-seeds the apt cache daily (its cron is in
  `.github/scheduler.yml`; also `workflow_dispatch`; not a required check).
  To dial the workers down without a platform release, pass the reusable's
  `workers` input from the `e2e-tests.yml` caller (e.g. `workers: "2"`).

## Workflow triggers and scheduled-run behavior

- **What makes this site deploy is generated from `_config.yml` `exclude:`.** The
  `paths` lists in `deploy-production.yml` and `deploy-preview.yml` are never edited by
  hand: change `exclude:`, then run
  `node .cms-platform/e2e/deploy-paths.js --write --site .`. e2e fails while they
  differ. An unknown file deploys. Rule and reasons: cms-platform's
  `docs/OPERATIONS.md`, "What makes a site deploy".
- **Every PR-triggered caller except `agent-checks` no longer fires on
  `pull_request: edited`** (read the `pull_request.types` in each workflow for
  the current set). A caller that skips emits **no check-run at all**, so an
  `edited` run WITHDRAWS a context an earlier run already reported green, and
  only a new SHA restores it — which a finished automated PR (a bump) never
  gets. The per-job `if:` that used to narrow `edited` to
  base retargets went with it. **`deploy-preview` keeps `closed`**: the
  reusable's teardown job fires only on that action (S3 `rm --recursive` +
  CloudFront invalidation + the preview bot-comment update), so dropping it
  would leak every closed PR's `pr-N/` prefix with no red check to show it.
- **The scheduled-run health audit no longer alerts on runs that never got a
  runner** — and this repo is where the class was found. All four 2026-08-06
  failures on tracking issue **#105** (`cms-automerge-nudge` ×2,
  `cms-media-roundtrip`, `publish-scheduled-posts`) were runner starvation: the
  job cancelled with `runner_id: 0` and an empty `runner_name`, ~15m02s from
  creation to cancellation, no steps run. Over a 168h window our alertable count
  goes **5 → 1**; the survivor is the genuine #220 stale-`platform_ref` failure
  (run 31242320695), which still alerts. #105 had already auto-closed on
  2026-08-10, so this is **prevention, not a repair** — the audit will open a
  FRESH issue on the next starvation event rather than reopening #105.
- **The loop deploy diagnostic gained merge-aware verdicts.** When a canary URL
  never reflects and the PR simply has not merged yet, it now reports
  `pr-awaiting-required-check` / `pr-required-check-red` (naming the check) and
  waits the merge out, instead of blaming the deploy chain. So an **older log
  line reading "NO deploy-production run fired … the chain never fired" is not
  evidence of a trigger problem** — before this fix a merely-slow auto-merge
  produced exactly that message. `no-deploy-fired` is still emitted, but only
  once the PR really has merged.

## Responsive overflow coverage (platform v0.1.126)

The [home layout](../_layouts/home.html) and [media layout](../_layouts/media.html)
load the [site stylesheet](../assets/css/jodidaniel.css) without the platform's
`main.css`, so it carries the iframe width limit and bare-table horizontal
scrolling rules. The platform's
[`responsive-overflow` spec](https://github.com/Adam-S-Daniel/cms-platform/blob/v0.1.126/e2e/responsive-overflow.spec.js)
was added by [platform PR #555](https://github.com/Adam-S-Daniel/cms-platform/pull/555)
for [issue #540](https://github.com/Adam-S-Daniel/cms-platform/issues/540) and
checks those rules.

## Resolved blockers (historical)

Formerly tracked in AGENTS.md; all three are resolved.

- ~~**#27 — saving fails: org OAuth App access restrictions.**~~ **RESOLVED.**
  The `jodidaniel` org's OAuth App restrictions blocked saves from `/admin`
  until an org owner approved the app. Editors now sign in through a GitHub App,
  to which those restrictions do not apply; see cms-platform's
  [`docs/ADMIN-AUTH-SECURITY.md`](https://github.com/Adam-S-Daniel/cms-platform/blob/main/docs/ADMIN-AUTH-SECURITY.md#rollout-record-2026-11-30).
- ~~**`CMS_E2E_PAT` repo secret not provisioned.**~~ **RESOLVED.** The secret
  is provisioned and the token-driven CMS automation reusables —
  `cms-automerge-nudge`, `auto-resolve-newline-conflict`, `sweep-stale-cms-prs`
  — are green. The sweep's earlier 30/30-failure streak was never a missing
  secret: it was a `cms-platform` bug where the sweep 404'd on this repo's
  missing `_e2e/`/`_posts/` directories (this single-page bio has neither),
  fixed upstream in cms-platform v0.1.49/v0.1.50 (PRs #127/#130 —
  "tolerate missing _e2e/_posts/uploads directories in consumers" /
  "discard gh api error-body stdout when directory listings fail"). Confirmed
  green on this repo after the bump.
- ~~**#28 — "Live Preview" 404s.**~~ **RESOLVED.** The site now ships
  `preview.md` (`layout: preview`, `permalink: /preview/`, mirroring
  adamdaniel.ai) + a friendly `404.html`, so the admin's Live Preview button
  reaches the gem's preview shell instead of a raw S3 `NoSuchKey`. The preview
  layout (shipped by `cms-platform-theme`, confirmed in the v0.1.7 pin) renders
  ONLY the empty preview chrome — no bio content coming-soon mode hides; drafts stream in over
  `postMessage`/`BroadcastChannel` at edit time. `404.html` links back to `/`
  only (no `/blog/` — single-page bio) and is `noindex,nofollow`. Build
  verification: `bundle exec jekyll build && ruby scripts/verify-build-artifacts.rb`
  asserts `_site/preview/index.html` + `_site/404.html` exist, the preview is
  noindex and bio-free, and the 404 body links home not to a blog. See #28.
