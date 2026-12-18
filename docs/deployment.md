# Branches, releases and deployment

How code gets from a pull request to casbs.stanford.edu.

## Branches

- `13.x` is the default and development branch. Branch from it and open PRs
  against it.
- `9.x` to `12.x` are old version branches. Don't build on them.
- Merge PRs with a **merge commit**. Never squash-merge a PR that contains a
  `git subtree` squash commit (see
  [upstream updates, section 9](upstream_updates.md#9-pr-and-merge-policy)).

## Environments

| Environment | URL | Drush alias |
|---|---|---|
| Dev | https://casbs-dev.stanford.edu | `@default.dev` |
| Test | https://casbs-test.stanford.edu | `@default.test` |
| Prod | https://casbs.stanford.edu | `@default.prod` |

All three run on Acquia Cloud, behind Akamai. Dev, Test and Prod must run the
same PHP version as the code expects (currently 8.4). When a release raises the
PHP requirement, change the PHP version on Test and Prod in the Acquia Cloud UI
as part of the deploy.

## What CI does

All of this is in `.github/workflows/`.

- **`tests.yml`** runs on every push: PHPUnit, the Codeception suites, and
  database updates against a copy of the production database. "All Tests Pass"
  is the required status check on `13.x`.
- **`deploy-main-branches.yml`**: every push to `13.x` builds an artifact and
  pushes it to Acquia as the `13.x` branch build. Dev normally tracks it.
- **`release.yml`**: when a PR into `13.x` is merged, it creates the next
  `7.x.y` release tag and GitHub release (with generated notes), then pushes a
  tag artifact named `YYYY-MM-DD_7.x.y` to Acquia with
  `drush sws:artifact:deploy`. You don't build artifacts by hand.

## Releasing to production

1. Merge the PR into `13.x` once tests pass. CI tags the release and pushes the
   tag artifact.
2. In Acquia Cloud, deploy the new `YYYY-MM-DD_7.x.y` tag to **Test**. The
   `hooks/common/post-code-deploy` hook runs `drush sws:multisite:update:parallel`,
   which runs `drush deploy` (updb, cim, cr).
3. Smoke-test Test: pages load, SAML login works, JSON:API requests work (see
   [known issues](known_issues.md#jsonapi-and-the-filemaker-sync)), the theme
   renders.
4. Deploy the same tag to **Prod** and smoke-test again.
5. Put Dev back on the `13.x` branch build if you moved it.
6. Tell the CASBS web team in #casbs-website when it's out, and close the Jira
   ticket on the CAS board.

Expect a deploy to take longer than usual when an update rebuilds content
access permissions. The 2026-12-17 security release took about 35 minutes on
Prod for that reason.

## Recurring work

- **Security advisories.** Drupal core and contrib security releases are
  applied as they come out, usually alongside the other SWS stacks. Use the
  [upstream update runbook](upstream_updates.md) when the fix arrives through
  stanford_profile or acsf-cardinalsites; otherwise update the package directly
  (`lando composer update vendor/package --with-dependencies`).
- **Quarterly maintenance.** SWS schedules quarterly maintenance and security
  updates for CASBS as SWSDEVOPS tickets. That's normally an upstream update
  plus `composer update` and a release.

## Changelog

`CHANGELOG.md` stopped being updated in 2023. Release notes now live in the
GitHub releases that `release.yml` creates.
