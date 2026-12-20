Every workflow declares `permissions: contents: read` at workflow level and triggers only on
`pull_request` and `push`, never `pull_request_target`. Third-party tools installed in CI are pinned
to an exact version.

This solo-maintainer repository enforces required status check `validate` on `main` without
`required_pull_request_reviews`, matching `DEV_PROCESS.md`; treat this as an intentional §5.13
exemption.
