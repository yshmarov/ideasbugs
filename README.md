# ideasbugs

[![Gem Version](https://img.shields.io/gem/v/ideasbugs)](https://rubygems.org/gems/ideasbugs)
[![Downloads](https://img.shields.io/gem/dt/ideasbugs)](https://rubygems.org/gems/ideasbugs)
[![CI](https://github.com/yshmarov/ideasbugs/actions/workflows/ci.yml/badge.svg)](https://github.com/yshmarov/ideasbugs/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](MIT-LICENSE)

**In-app product feedback for Rails.** A "Send feedback" widget plus a triage
dashboard — bug reports, feature requests, screenshots — all in your own
database. Self-hosted alternative to Canny.

<table>
<tr>
<td width="36%" valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/widget-dark.png">
  <img alt="The feedback widget: type, section, message, screenshots" src="docs/screenshots/widget-light.png">
</picture>
</td>
<td width="64%" valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/dashboard-dark.png">
  <img alt="The triage dashboard: status tabs, filters, search" src="docs/screenshots/dashboard-light.png">
</picture>
</td>
</tr>
</table>

## Install

```ruby
# Gemfile
gem "ideasbugs"
```

```bash
bundle install
bin/rails generate ideasbugs:install
bin/rails db:migrate
```

```erb
<%# app/views/layouts/application.html.erb, before </body> %>
<%= ideasbugs_tag %>
```

That's it. A floating **Feedback** button appears bottom-right; submissions
land at `/feedback`.

Optional demo data:

```bash
bin/rails ideasbugs:seed_demo
```

It creates three idempotent sample submissions across the open, in-review, and
resolved states. Running the task again refreshes those records instead of
duplicating them.

> [!IMPORTANT]
> The dashboard defaults to **development only**. Set `authorize_admin` before
> you deploy — see [Configure](#configure).

Ruby >= 3.2 · Rails >= 7.1 and < 9 · Active Storage only if you want screenshots ·
CSRF token comes from `csrf_meta_tags`, already in a standard Rails layout.

Installing with a coding agent? Point it at [AGENTS.md](AGENTS.md) — the same
steps in the order an agent needs them, plus the gates it tends to get wrong and
the things it should not do. It ships inside the gem, so
`cat "$(bundle show ideasbugs)/AGENTS.md"` works from any app that bundles it.

## What you get

|              |                                                                          |
| ------------ | ------------------------------------------------------------------------ |
| **Widget**   | Type (bug / feature / other), optional section, message, up to 3 screenshots |
| **Dashboard**| Status tabs (open → in review → resolved), type filter, search, inline screenshots, duplicates |
| **Storage**  | `ideasbugs_feedbacks` — ordinary Active Record rows you can query and export |
| **Deps**     | None. Plain JS — no Tailwind, no Stimulus, no importmap, no build step    |
| **Auth**     | Lambdas over the raw request — Devise, Rails 8 auth, Basic auth, anything |
| **i18n**     | 27 languages, RTL mirrored, English fallback                             |
| **Theme**    | Follows your page's CSS `color-scheme`, or the system if it has none      |
| **Turbo**    | Works with Turbo Drive out of the box                                    |
| **CSP**      | Carries the request nonce. Works under strict `script-src`               |

## Why not Canny

|                          | `ideasbugs`               | Hosted feedback SaaS   |
| ------------------------ | ------------------------- | ---------------------- |
| Cost                     | Free, MIT                 | Monthly, often per-seat |
| Where feedback lives     | Your database             | The vendor's           |
| Who users log in as      | Already signed in to your app | A second account   |
| Attribution              | Your `current_user`       | Email they type        |
| Querying / exporting     | Plain Active Record       | Their API              |
| Public voting board      | [On the roadmap](https://github.com/yshmarov/ideasbugs/issues/1) | ✅ |

## Configure

Everything is optional — a fresh install works with zero config. In
`config/initializers/ideasbugs.rb`:

| Option                | Default                     | What it does                                        |
| --------------------- | --------------------------- | --------------------------------------------------- |
| `authorize_admin`     | development only            | **Who can read the dashboard.** Override before deploying |
| `base_controller_class` | `ActionController::Base` | Controller the dashboard inherits — name your admin's and it adopts its layout, helpers and auth |
| `admin_layout`        | the gem's own               | Just the shell, if you don't want the whole controller |
| `enabled`             | everyone                    | Who can send feedback. `false` hides the widget and rejects posts |
| `current_user`        | `nil`                       | Attribute a submission to a user. Receives the request |
| `author_label`        | the user's `email`          | Short label stored and shown in the dashboard        |
| `tenant`              | `nil`                       | One board per tenant — see [Multi-tenancy](#multi-tenancy) |
| `kinds`               | `%w[bug feature other]`     | Feedback types. Labels via `ideasbugs.kinds.<kind>`  |
| `sections`            | `[]`                        | App areas shown as a select. Empty hides it          |
| `screenshots`         | `true`                      | Allow uploads (needs Active Storage)                 |
| `max_screenshots`     | `3`                         | Enforced server-side                                 |
| `max_screenshot_size` | `5.megabytes`               | Enforced server-side                                 |
| `storage_service`     | app default                 | Active Storage service for screenshots (`storage.yml` key) |
| `rate_limit`          | `{ to: 10, within: 1.minute }` | Per-IP throttle (Rails 7.2+). `nil` disables      |
| `show_button`         | `true`                      | The floating button. `false` to use your own trigger |
| `button_label`        | `nil`                       | Fixed button text. `nil` uses the localized default  |
| `mount_path`          | `"/feedback"`               | Keep in sync with `mount` in `routes.rb`             |
| `on_submit`           | no-op                       | Runs inline after each save — Slack, email, tickets  |

Gates receive the **raw request**, so they work with any auth:

```ruby
# Devise / Warden
config.current_user    = ->(request) { request.env["warden"]&.user }
config.authorize_admin = ->(request) { request.env["warden"]&.user&.admin? }

# Rails 8 built-in auth (bin/rails generate authentication)
config.current_user = lambda do |request|
  token = request.cookies["session_token"]
  Session.find_signed(token)&.user if token
end

# Anything else based on the request
config.authorize_admin = ->(request) { Flipper.enabled?(:feedback_admin) }
```

<details>
<summary><b>Other ways to protect the dashboard</b></summary>

Wrap the mount in a routing constraint — the lambda still applies on top:

```ruby
authenticate :user, ->(user) { user.admin? } do
  mount Ideasbugs::Engine => "/feedback"
end
```

</details>

<details>
<summary><b>Notifications on new feedback</b></summary>

`on_submit` runs inline after each save — keep it fast or hand off to a job:

```ruby
config.on_submit = ->(feedback) do
  SlackNotifier.post("New #{feedback.kind}: #{feedback.message.truncate(100)}")
end
```

</details>

## Trigger it from your own UI

Prefer a nav item over the floating button? Add `data-ideasbugs-open` to any
element, and optionally set `config.show_button = false`.

Gate the trigger with the same check the widget uses — `ideasbugs_tag` renders
nothing when `enabled` rejects the request, so an unguarded trigger is a dead
button for those users. `ideasbugs.title` ships in every bundled language:

```erb
<% if Ideasbugs.enabled?(request) %>
  <button data-ideasbugs-open><%= t("ideasbugs.title") %></button>
<% end %>
```

<details>
<summary><b>Loading the widget on one page only</b></summary>

`ideasbugs_tag` in the layout puts the widget on every page. If your only
trigger lives on one page, render the tag there instead:

```erb
<%# layouts/application.html.erb %>
<head>
  <%= yield :head %>
</head>

<%# users/show.html.erb — the page with the trigger %>
<% content_for :head, ideasbugs_tag %>
```

Turbo-safe either way: the script installs its document-level listeners once
per session and re-renders on `turbo:load`.

**Trade-off:** a `data-ideasbugs-open` element on a page that never rendered
the tag silently does nothing. If triggers appear on several pages, keep the
tag in the layout.

</details>

## Screenshots

Uploads use Active Storage — run `bin/rails active_storage:install` if you
haven't. Count, size and content type are enforced server-side. If Active
Storage isn't loaded, the upload control doesn't render and uploads are
rejected.

## The data

Submissions are ordinary records:

```ruby
Ideasbugs::Feedback.where(status: "open").newest_first.each do |feedback|
  puts "[#{feedback.kind}] #{feedback.message} — #{feedback.author_label}"
end
```

Each row stores `kind`, `section`, `message`, `status` (`open` / `in_review` /
`resolved`), `page_url`, `user_agent`, an optional `tenant`, and optional
`author_id` / `author_type` / `author_label`. `author_type` is the author's
class (`polymorphic_name` for Active Record models), so ids from different
kinds of author cannot be confused. Screenshots are Active Storage attachments
(`feedback.screenshots`). `duplicate_of_id` points a duplicate at its original.

## Duplicates

When two people ask for the same thing, open one in the dashboard and mark it
as a duplicate of the other by number. The duplicate leaves the queue but keeps
its own words, author and screenshots, and the original lists it with a count.
**Not a duplicate** puts it back. Nothing is merged, so marking is safe to undo.

```ruby
duplicate.mark_duplicate_of!(original) # one level deep, see below
original.duplicates                    # an ordinary relation
Ideasbugs::Feedback.originals          # everything that isn't a duplicate
duplicate.unmark_duplicate!
```

The link is always one level deep. A duplicate of a duplicate points at the
original, marking an original moves its own duplicates along with it, and
marking an original as a duplicate of one of its duplicates swaps the two.
Both must be on the same board (tenant). Deleting an original puts its
duplicates back in the queue. A duplicate follows its original's status in the
dashboard and keeps its own `status` for when it is unmarked.

**Upgrading from 1.2 or earlier:** run
`bin/rails generate ideasbugs:duplicates && bin/rails db:migrate`. Until then
the dashboard works as before, without duplicate controls.

**Upgrading from 1.3 or earlier:** run
`bin/rails generate ideasbugs:author_type && bin/rails db:migrate` to store
the author's class. Until then `author_type` stays empty. Existing rows keep a
nil type; backfill it if all your authors share one class.

## File feedback from your own API

The widget is one way in. If your app already has an API, one endpoint lets
scripts, integrations and AI agents file feedback with the tokens they already
use for the rest of it. `Ideasbugs::Feedback.submit` applies the widget's rules
(page URL privacy filtering, attribution, screenshot limits, `on_submit`), so
API feedback lands in the same dashboard and nothing drifts:

```ruby
# config/routes.rb
namespace :api do
  resource :feedback, only: :create
end
```

```ruby
# app/controllers/api/feedbacks_controller.rb
class Api::FeedbacksController < Api::BaseController # your token-authenticated base
  rate_limit to: 10, within: 1.minute, by: -> { current_user.id }

  def create
    feedback = Ideasbugs::Feedback.submit(
      params.require(:feedback).permit(:kind, :section, :message, :page_url),
      author: current_user,
      tenant: Current.organization&.to_gid&.to_s, # what config.tenant returns; omit for one board
      user_agent: request.user_agent
    )

    if feedback.persisted?
      render json: { id: feedback.id, kind: feedback.kind, status: feedback.status }, status: :created
    else
      render json: { errors: feedback.errors.full_messages }, status: :unprocessable_entity
    end
  end
end
```

```bash
curl -X POST https://app.example.com/api/feedback \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"feedback":{"kind":"bug","message":"The yearly export times out."}}'
```

`submit` reads only `kind`, `section`, `message` and `page_url`, and returns
the record: check `persisted?` and `errors`. Your endpoint still owns:

- **Authentication.** The gem has no tokens of its own. Attribute feedback to
  the token's user so the dashboard shows who sent it. A token that belongs to
  no user can be the author itself: `author_type` records which it was.
- **The gates.** `config.enabled` and `config.rate_limit` guard the widget's
  endpoint only. Apply the same rule and a throttle here.
- **The tenant.** Pass the key `config.tenant` would return for that user, or
  the feedback lands on the global board.
- **Screenshots.** Pass uploaded files as `screenshots:` from a multipart
  request. A JSON-only endpoint can stay text-only.

To let agents find it, list the endpoint in your API docs or OpenAPI schema
like any other.

## Multi-tenancy

Give each customer its own board — its own submissions, its own dashboard —
with one resolver:

```ruby
config.tenant = ->(request) { Current.organization&.to_gid&.to_s }
```

Return an **opaque key**: a GlobalID, an id, a subdomain, a slug. The gem never
takes a foreign key into your models and never needs to know what a Customer
is. It stamps the key on each submission and scopes the dashboard (and
screenshot access) to it. `nil` — the default — is a single global board, so
single-tenant apps need none of this.

Authorization composes: `authorize_admin` says *who* is an admin, `tenant` says
*which* tenant they're in. A customer's admin sees only their own board, and a
cross-tenant id 404s.

<details>
<summary><b>Optional model sugar, and upgrading an existing install</b></summary>

A veneer over the string key, not a new coupling:

```ruby
class Customer < ApplicationRecord
  has_feedback              # keyed by to_gid.to_s (match config.tenant)
end

customer.feedback.open      # a normal Active Record relation
```

Apps that skip the concern still get full multi-tenancy from the resolver
alone. Keying by something other than GlobalID? Pass a matching resolver to
both: `has_feedback(key: ->(c){ c.subdomain })` and the same in
`config.tenant`.

**Upgrading:** the `tenant` column is additive and nullable. Run
`bin/rails generate ideasbugs:tenant && bin/rails db:migrate` (a fresh install
already includes it). Existing rows keep a `nil` tenant — the global board — so
nothing changes until you set `config.tenant`.

</details>

## Compatibility and public API

The following are the model and integration contracts that 1.x will keep
stable under semantic versioning:

- `Ideasbugs::Feedback`, including `kind`, `section`, `message`, `status`,
  `page_url`, `user_agent`, `tenant`, `author_id`, `author_type`, `author_label`, timestamps,
  `STATUSES`, status helpers/scopes, `newest_first`, `for_tenant`, gated
  `screenshots`, `Feedback.submit`, and the duplicate API (`duplicate_of`,
  `duplicates`, `duplicate?`, `originals`, `mark_duplicate_of!`,
  `unmark_duplicate!`).
- `has_feedback` and the host-model collection it defines.
- `Ideasbugs.configure` and the documented configuration options.
- `mount_ideasbugs`, `ideasbugs_tag`, and `data-ideasbugs-open`.
- `config.on_submit`, called with the saved `Ideasbugs::Feedback`.

`Feedback` is intentional domain language and will not be renamed to a generic
`Post` during 1.x. Engine controllers, partials, CSS classes, generated HTML,
and widget implementation objects are private. Incompatible changes to the
public list above wait for a new major version; a deprecation normally ships
first.

## Localization

Every string resolves through Rails I18n under `ideasbugs.*` and follows the
current `I18n.locale`. 27 languages ship; missing keys fall back to English;
RTL locales render mirrored.

<details>
<summary><b>Bundled languages, and overriding the copy</b></summary>

Arabic, Bengali, Bulgarian, Chinese (Simplified), Croatian, Dutch, English,
French, German, Greek, Hindi, Indonesian, Italian, Japanese, Korean,
Luxembourgish, Polish, Portuguese, Romanian, Russian, Slovenian, Spanish,
Thai, Turkish, Ukrainian, Urdu, Vietnamese.

Define the keys in your own locale files — yours win over the gem's:

```yaml
# config/locales/nl.yml
nl:
  ideasbugs:
    button: "Feedback"
    title: "Feedback versturen"
    kinds:
      bug: "Fout melden"
      feature: "Functie aanvragen"
      other: "Overig"
    # …see config/locales/ideasbugs.en.yml for the full key list
```

Custom kinds get labels the same way (`ideasbugs.kinds.<kind>`), falling back
to `kind.humanize`.

</details>

## Security

See [SECURITY.md](https://github.com/yshmarov/ideasbugs/blob/main/SECURITY.md)
for supported versions, private vulnerability reporting, the complete
stored-data boundary, and deletion/retention guidance.

- **Both gates run server-side**, on every request. The dashboard denies
  everything outside development until you configure `authorize_admin`.
- **Screenshots stream through the dashboard's own gate** — never public Active
  Storage blob URLs. A screenshot can contain anything the user's screen
  showed, so it's reachable only by someone who passes `authorize_admin`,
  whatever your app's blob settings are.
- **A hidden honeypot field** drops guest submissions from bots that fill every
  field.
- **Rate-limited per IP** (10/min by default, Rails 7.2+), so one bot can't
  flood your database with uploads.
- **Uploads validated server-side** — count, size, and images-only content
  type — regardless of what the client claims.
- **CSP nonce carried** from `ActionDispatch`. Runtime config ships as
  `<script type="application/json">` (data, not code), so it needs no nonce and
  survives Turbo visits.
- **No foreign key into your user table.** Attribution is loose fields, so the
  gem never couples to your user model.
- **The host owns retention and deletion.** Feedback can contain personal data,
  and screenshots can contain anything visible on the user's screen. Delete a
  row with `Ideasbugs::Feedback.find(id).destroy!`, then apply your object-store,
  backup, cache, and export retention policies separately.

## Development

```bash
bin/setup
bundle exec rake test         # unit + integration
bundle exec rake test:system  # browser tests (headless Chrome)
bundle exec rubocop
```

Tests run against a dummy Rails app in `test/dummy`; the widget is covered by
Capybara system tests in a real browser. CI runs Rails 7.1 / 7.2 / 8.0 / 8.1
against Ruby 3.2–4.0 (per-version Gemfiles in `gemfiles/`). Rails 9 is outside
the 1.x dependency contract until it passes the suite.

## One family

Five Rails engines built on the same backbone, so adopting a second one is
mostly muscle memory:

| Gem | What it does |
| --- | --- |
| [testimonials](https://github.com/yshmarov/testimonials) | Testimonials, reviews and NPS — text and video, collected in your own app |
| **ideasbugs** *(this gem)* | In-app bug reports and feature requests, with a triage queue |
| [livechat](https://github.com/yshmarov/livechat) | Live chat between your visitors and your agents, self-hosted |
| [product_tours](https://github.com/yshmarov/product_tours) | In-app video tutorials, opened in a modal from your own buttons |
| [i18n_proofreading](https://github.com/yshmarov/i18n_proofreading) | In-context translation fixes suggested by your own users |

They share the install shape (`generate <gem>:install`, mount, one initializer),
the same host hooks (`base_controller_class` to inherit your admin's controller,
`admin_layout` for just the shell), one dashboard design system — the same
two-pane layout, colour tokens and components in all five, scoped so it cannot
touch your own CSS — and migrations that follow your app's `primary_key_type`.

## License

MIT. Formerly published as `feedback_engine` — see the
[CHANGELOG](CHANGELOG.md) for rename notes.

## Rails edge and Ractors

Rails edge is tested alongside Rails 7.1–8.1. Experimental Ruby 4.0+ Ractor hosting
requires additional upstream dependencies and freezes configuration at startup.
See [the Ractor hosting guide](docs/ractors.md) for callbacks, requirements and checks.
