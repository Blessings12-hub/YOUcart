# How releases work

A **release** is a version number (for example `v0.2.0`) pinned to one exact state of the code that passed every check, with a short note of what changed. There are no releases yet. This is the process to use from the first one.

## Version numbers

`vMAJOR.MINOR.PATCH`, and it must equal `version` in `mobile/app.json` (today `0.1.0`).
- PATCH (0.1.1): fixes only.
- MINOR (0.2.0): new features, nothing removed.
- MAJOR (1.0.0): the first public launch, and any change that breaks older app versions.

Phone builds also carry numbers the stores need: `android.versionCode` and `ios.buildNumber` in `app.json`. The `production` build profile raises them automatically (`"autoIncrement": true`, `appVersionSource: remote`), so you never edit them by hand.

## Before any release

1. `docs/LAUNCH_CHECKLIST.md` items for this release are ticked, on TEST first.
2. The CI checks are green on `main`: Migrations and security tests, App typecheck and unit tests, Web build.
3. Every new migration is applied to LIVE (the TEST database gets them automatically from the "Update the TEST database" workflow after a merge to `main`; LIVE is applied by hand, in number order).
4. Edge Functions changed in this release are deployed to LIVE and TEST.
5. `CHANGELOG.md` has a heading for the new version written exactly like `## 0.2.0` (move the "Unreleased" lines under it). The release workflow looks for that heading.

## Making the release (all from a phone)

1. Pull request: set `version` in `mobile/app.json`, update `CHANGELOG.md`, merge it.
2. GitHub, repo, Releases, "Draft a new release", Choose a tag: type `v0.2.0` and "Create new tag on publish", target `main`. Publish.
   The workflow `.github/workflows/release.yml` then runs on that tag: it re-runs the checks, refuses to continue if the tag and `app.json` version disagree, and attaches the notes. If it fails, delete the release and tag, fix the cause, and publish again.
3. The website already deploys from `main` by itself (Vercel). The release tag records which commit that was.
4. Phone builds: `eas build --platform android --profile production` (see `docs/PUSH_AND_PHONE_SETUP.md`). Note the build link in the release notes.

## Rolling back

- Website: Vercel, project `youcart-mobile`, Deployments, choose the last good one, "Promote" or "Rollback".
- Database: migrations are not undone. Fix forward with a new migration. `docs/BACKUPS.md` covers restoring from a backup.
- Phone app: users keep the version they installed. Publish a fixed build; do not rely on being able to pull an old one back.

## First release

Do not tag `v0.1.0` or `v1.0.0` yet. Tag the first release only after Phase 1 of the launch checklist has been done on real phones. A tag on code that has never been run on a phone would suggest a quality it does not have.
