# jodidaniel.com

## Visual Design

The design language ("marked up": a screen annotated by hand) is described in the
header comment of `assets/css/jodidaniel.css` and in [AGENTS.md](AGENTS.md).

## Content Sections

The page is `index.html` (`layout: home` → `_layouts/home.html`). `mockup.html`
is the original copy mockup (excluded from the build), not a design reference.
All copy is editable via `/admin` (Decap CMS). See [AGENTS.md](AGENTS.md) for
coming-soon mode (`site_live`) and OAuth details, and
[docs/CONTENT-MODEL.md](docs/CONTENT-MODEL.md) for the full content model.

1. **Header** - Name and tagline (`_data/header.yml`)
2. **About/Intro** - Profile photo, bio paragraphs, in-page nav (`_data/about.yml`)
3. **Expertise** - Practice-area cards (`_expertise/` collection, ordered by `weight`)
4. **Experience** - Timeline of professional history (`_experience/` collection)
5. **Accomplishments** - Key career achievements (`_accomplishments/` collection)
6. **Media** - Publications, podcasts, speaking, press, grouped by `category` (`_media/` collection)
7. **Education** - J.D., M.P.H., and B.A. credentials (`_education/` collection)
8. **Contact** - Links to WSGR profile and LinkedIn (`_data/contact.yml`)

Site-wide settings — including coming-soon mode (`site_live`: coming-soon page vs. full bio),
coming-soon/footer copyright, and section headings — live in
`_data/settings.yml`.
