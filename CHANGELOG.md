# Changelog

Notable changes to this repository. Dates are when the change reached `development`.

## Unreleased

### Added
- Dependabot: weekly grouped updates for Terraform providers in every deployable folder,
  GitHub Actions, and the 4tAnalyst image's Python base (patch updates only), all aimed at
  `development`.
- The shared Gatecrest Labs security checks (CodeQL, gitleaks secret scan, dependency review),
  warn-only, on pull requests, pushes to `main` and `development`, and weekly.
- This changelog.

### Changed
- First Dependabot updates: the check workflow uses newer checkout and Terraform setup steps,
  and the older chkHealth folders (`aws-ecs`, `gcp-cloudrun`) move to the AWS 6 and Google 8
  providers the rest of the repository already uses, with the matching AWS VPC module.

## 2026-12-30
- Recorded GKE testing of 4tHealth+, 4tLog and 4tExecutive in the status table.

## 2026-12-25
- Added chkHealth on EKS and AKS.

## 2026-12-23
- Added 4tHealth+, 4tHealth, 4tLog, f5Health, 4tExecutive and 4tAnalyst (with a production
  image) on GKE, on an extended shared app module.
- chkHealth can email reports from a mail settings secret.
- Added a local smoke test and a script for secret files.
- Fixed problems found in the first GKE deployment, and stopped GKE Autopilot defaults showing
  as changes on every plan.
- Work now happens on `development`, checked on every push.

## 2026-12-22
- First version: shared app module, GCP network and VPN modules, GCP platform and internal entry
  point, chkHealth on GKE, ECS and Cloud Run, image and secret scripts, platform guides and
  locked providers.
