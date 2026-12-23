# Contributing

This is a work in progress. Reports from real deployments are the most useful contribution:
open an issue saying which app and platform you tried, and what happened.

Changes are made on the `development` branch and merged into `main` once they are ready. Open pull
requests against `development`.

Before opening a pull request:

1. Run `scripts/check.sh`. It needs Terraform, TFLint and Trivy, and no cloud credentials.
2. Add or update a test in the module's `tests/` folder for any behaviour you change.
3. Never commit state files, `terraform.tfvars`, keys, certificates, or names and addresses
   from a real network. Use `example.com`, `example.internal` and documentation address ranges.
