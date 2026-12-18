# Known issues and gotchas

Things that have bitten CASBS before, and what to do about them.

## CASBS field storage lives in the config split (data-loss risk)

**Status: open.** The fix is on the `config-split-fix` branch (3 commits,
2025-12) and hasn't been merged.

During the Drupal 10 to 11 upgrade, the CASBS field configs went into the
`casbs` config split, through these `complete_list` patterns in
`config_split.config_split.casbs.yml`:

```yaml
- 'field.field.node.stanford_person.su_casbs_*'
- 'field.storage.node.su_casbs_*'
```

If a `config:import` ever runs **without the `casbs` split active**, Drupal
treats those fields as deleted and marks their data `deleted = 1`. The data
isn't gone, but it's hidden, and cron purges it later. It already happened
once, during the Drupal 11 upgrade work in late 2025: book and person fields
such as `su_casbs_author_name`, `su_casbs_book_title` and
`su_casbs_person_book_links` went blank.

**If CASBS book or person fields go blank after a config import:**

1. Don't run cron. Cron purges the hidden field data for good.
2. Confirm the cause: rows in `node__su_casbs_*` and
   `node_revision__su_casbs_*` with `deleted = 1`.
3. Restore them as a stopgap, for each affected field table:

   ```sql
   UPDATE node__su_casbs_<field> SET deleted = 0 WHERE deleted = 1;
   UPDATE node_revision__su_casbs_<field> SET deleted = 0 WHERE deleted = 1;
   ```

4. Clear caches and check the content.

The stopgap alone won't hold: the next import without the split re-breaks it.

**Permanent fix:** move `field.storage.node.su_casbs_*` (and the
`stanford_person` field instances that hold data) out of `split/casbs/` into
the base `config/sync/`, and remove those two patterns from the split's
`complete_list`. Field storage that holds data should never live in a config
split. The `config-split-fix` branch does this; rebase it onto `13.x`, test it
against a fresh prod database copy (`sync-casbs`, then `drush deploy` twice,
then `config:status`), and ship it.

## JSON:API and the FileMaker sync

CASBS book and person content is created and updated by an external script that
syncs from CASBS's FileMaker database through Drupal's JSON:API
(`/jsonapi/node/casbs_book`, `/jsonapi/node/stanford_person`). The CASBS web
team maintains that script; ask them for access before changing anything it
depends on.

- The script authenticates with HTTP Basic as a dedicated service account. Its
  credentials are kept in the SWS password vault, not in this repo.
- **Akamai rate limit:** more than 5 authentication failures in 5 seconds gets
  the caller's IP blocked for about 10 minutes. If JSON:API suddenly returns
  errors for everything while you're testing, stop and wait 10 minutes.
- Settings the sync depends on, which upstream updates must not undo (see the
  [upstream update review checklist](upstream_updates.md#7-review-checklist)):
  - `jsonapi.settings`: `read_only` must be `false`. Upstream ships `true`;
    the `casbs` split flips it with
    `split/casbs/config_split.patch.jsonapi.settings.yml`.
  - `jsonapi_extras.settings`: `default_disabled` must be `false` (also flipped
    by a split patch, `config_split.patch.jsonapi_extras.settings.yml`)
  - `samlauth.authentication`: `site_developer` and `decoupled_site_users`
    must stay in `drupal_login_roles`
  - `core.extension`: keep `basic_auth` enabled
- `drupal/jsonapi_views` is pinned to `~1.1.0` (a root `conflict`) because the
  sync was tested against it. Don't relax the pin without testing the sync.
- Test against Dev or Test first with `curl`, using `Accept:
  application/vnd.api+json` and `Content-type: application/vnd.api+json`. A GET
  of a single `casbs_book` node is the quickest check.

## `drupal/redirect` is pinned to 1.13.0

Added in [#104](https://github.com/SU-SWS/ace-casbsgryphon/pull/104)
(2026-12-17). A new redirect release came out the same day and broke the
redirect patch the stack applies (drupal.org issue 3018897), so
`composer install` failed. Remove the pin once that patch is updated or no
longer needed, and confirm that `composer install` applies every patch cleanly.

## Delete `UpgradeWorkaroundCommands.php`

`drush/casbs/src/Drush/Commands/UpgradeWorkaroundCommands.php` was a one-time
graphql 5 workaround for the 13.x upgrade (SWSDEVOPS-347), meant to be deleted
after the first successful prod deploy of 13.x. That deploy has happened, so the
file can go. It's guarded to be a no-op once the updates have run, so it's
harmless until then.

## Running tests against a prod copy

Some Codeception tests fail against a production database copy and create and
delete content. Run them against a fresh install, as CI does. See
[Running tests](../README.md#running-tests).
