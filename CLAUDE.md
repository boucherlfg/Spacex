# Project guidelines

- This is a Godot project exported for Web and deployed to GitHub Pages by `.github/workflows/deploy.yml`.
- **Always push directly to `main`.** Do not use feature branches or pull requests. Pushing to `main` triggers the build/deploy pipeline.
- After every push, start a **background task** that polls the GitHub Actions run for that commit until it completes, and report success or failure (with the failing job's logs on failure):

  ```bash
  SHA=$(git rev-parse HEAD)
  until s=$(gh api "repos/boucherlfg/spacex/actions/runs?head_sha=$SHA&per_page=1" --jq '.workflow_runs[0] | "\(.status) \(.conclusion)"') && [[ "$s" == completed* ]]; do sleep 15; done
  echo "Pipeline finished: $s"
  ```
  Run it with `run_in_background: true` so work can continue while the pipeline runs.
- **If the pipeline fails, fix it.** Fetch the failing run's logs (`gh run view <run_id> --log-failed` or `gh api repos/boucherlfg/spacex/actions/runs/<run_id>/jobs`), find the root cause, commit a fix, and push to `main` again. Then poll the new run in the background and repeat until it succeeds. Never skip, disable or remove a step just to get a green run.
