# Agilenut Tap

Casks that Homebrew disabled under its macOS Gatekeeper policy, kept
installable here.

Homebrew disables a cask whose download fails its Gatekeeper check, and offers
no flag to install one regardless. But `brew audit` runs that check for official
taps only, so a third-party tap can still carry such a cask. Nothing about the
download changes: the app is the same file from the same upstream release.

One cask so far: `alacritty`. Homebrew disabled it on 2026-09-01 because the
`.dmg` from the Alacritty release is ad-hoc signed rather than notarized.

## Installing

```sh
brew install --cask agilenut/tap/alacritty
```

That taps this repository on first use and marks the cask trusted, which
Homebrew now requires for any cask from a non-official tap. `brew bundle` does
not mark it, so a `Brewfile` entry has to carry the trust itself:

```ruby
cask "agilenut/tap/alacritty", trusted: true
```

Use the full `agilenut/tap/alacritty` token every time, never a bare
`alacritty`. Homebrew resolves a bare token against the official tap first,
where the disabled cask is still present, so `brew install --cask alacritty`
fails even with this tap added.

Uninstall the official `alacritty` cask first, with
`brew uninstall --cask alacritty`. Homebrew keys installed casks by token, with
no tap in the key, so otherwise it reads the tap's cask as already installed
and prints "Not upgrading alacritty, the latest version is already installed".
You keep running the official cask's copy of Alacritty, and `brew upgrade` will
not switch you to this tap's cask while the caskfile Homebrew has on record is
the disabled official one.
Uninstalling leaves your configuration alone, since removing that takes the
separate `--zap` flag.

## What you are installing

Each cask is copied from [homebrew-cask][cask] with its `disable!` line removed
and nothing else changed.

Apple never screened the app before distribution and cannot revoke it, because
an ad-hoc signature carries no Developer ID and no notarization ticket. The
`sha256` in the cask pins the exact bytes, which catches a swapped release
asset or a tampered download, but it attests nothing about what those bytes do.

The casks leave macOS's quarantine attribute in place on purpose. The first
launch is blocked until you approve the app once in System Settings → Privacy &
Security, and that prompt is how macOS tells you the app is not notarized.

## Support

A personal tap, maintained for one person's machines, with no promise of
support. If you use it, read the cask first: it is a short file, and you should
know what you are tapping.

## License

BSD 2-Clause, the same license as homebrew-cask. `LICENSE` keeps
homebrew-cask's copyright notice, which covers the copied cask definitions;
this tap's own files are under the same license.

## Maintaining

After cloning, wire the lint hooks once with `brew install pre-commit &&
pre-commit install`. CI lints the workflows, the cask and the `.sh` scripts.
The scripts follow Homebrew's shell style, which `.editorconfig` and the
shellcheck hook match. Markdown, the
[bats](https://github.com/bats-core/bats-core) tests in `tools/tests/`, large
files and secret detection run only in these hooks, so a fresh clone without
them can commit a secret that nothing downstream will catch.
Run the tests by hand with `pre-commit run bats --all-files`.

`tools/setup-github-repo.sh` sets the repository's GitHub settings, including
the `main` ruleset with its required check and the list of actions allowed to
run. Re-running it puts back anything changed in the UI; `--check` compares the
live settings with the declared ones and changes nothing. `--help` says when it
exits 1, and each run also names the one setting it can't set.

Workflows reference actions by version tag, and `.github/workflows/actions.lock`
pins the commit behind each tag. After changing a `uses:` line by hand, run
`gh actions-lock` and commit the lockfile, or CI fails. Dependabot updates the
lockfile in its own pull requests.

The lockfile format can change between releases, so use the release that the
"Verify actions.lock" step in `tests.yml` pins. `gh extension install` won't
replace a copy that's already installed, so if you have one, remove it first:

```sh
gh extension remove actions-lock
gh extension install github/gh-actions-lock --pin <release>
```

Each cask keeps its `livecheck` block, so a daily `brew bump` run opens a pull
request here when upstream releases a new version. That needs "Allow GitHub
Actions to create and approve pull requests", which the setup script turns on.
Without it the run pushes its branch, then fails on the refused pull request,
leaving the branch behind with no pull request against it.

The run opens these pull requests with `GITHUB_TOKEN`, so GitHub holds their
workflow runs until someone with write access selects "Approve workflows to run"
on the pull request. The pull request can't merge until its required check
passes.

Read the diff before approving the runs. CI and the command below both evaluate the cask
file as Ruby, so approving the runs, or running `brew fetch` with the branch
checked out, runs whatever that branch contains. If the diff changes anything
but a plain version number in `version` and the quoted hex in `sha256`, review
it as a code change before you approve the runs or run `brew fetch`.

Then check the download. `brew fetch` reads the cask from the local tap
checkout rather than from the pull request, and it trusts its download cache,
so the branch has to be checked out there and the cache forced:

```sh
cd "$(brew --repo agilenut/tap)"
git fetch origin <branch> && git switch -C <branch> origin/<branch> \
  && HOMEBREW_CASK_OPTS=--require-sha brew fetch --force --cask agilenut/tap/alacritty
git switch main
```

`brew fetch` fails if the pull request's `sha256` does not match what upstream
serves now, and `--require-sha` fails a `sha256` of `:no_check`. The `&&` chain
is deliberate: without it a failed switch still runs the fetch, against `main`
rather than the branch. A deleted `sha256` stanza is the one case left
uncovered, because `brew fetch` then skips the cask and exits 0.

Run the last line whatever happens. Until the checkout is back on `main`, any
install of this cask on this machine reads the branch.

[cask]: https://github.com/Homebrew/homebrew-cask
