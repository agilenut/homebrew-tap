# Agilenut Tap

Casks that Homebrew disabled under its macOS Gatekeeper policy, kept
installable here.

Homebrew offers no flag to install a disabled cask anyway. But its Gatekeeper
check runs during `brew audit`, which applies only to official taps, so a
third-party tap can still carry the cask. Nothing about the download changes:
the app is the same file from the same upstream release.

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

If the official `alacritty` cask is still installed, uninstall it first with
`brew uninstall --cask alacritty`. Homebrew keys installed casks by token
alone, with no tap in the key, so it reads this one as already present and
prints "Not upgrading alacritty, the latest version is already installed"
without ever touching the app. Uninstalling leaves your configuration where it
is, since removing that takes the separate `--zap` switch.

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

Each cask keeps its `livecheck` block, so a daily `brew bump` run opens a pull
request here when upstream releases a new version. That needs "Allow GitHub
Actions to create and approve pull requests" enabled in the repository
settings. Without it the run pushes its branch, then fails on the refused pull
request, leaving the branch behind with no pull request against it.

Those pull requests arrive with no checks: GitHub starts no workflow run for a
pull request opened with `GITHUB_TOKEN`. Check one yourself before merging.
`brew fetch` reads the cask from the local tap checkout rather than from the
pull request, and it trusts its download cache, so check the branch out there
and pass `--force`:

```sh
cd "$(brew --repo agilenut/tap)"
git fetch origin <branch> && git switch <branch>
brew fetch --force --cask agilenut/tap/alacritty
git switch main
```

That fails if the pull request's `sha256` does not match what upstream serves
now. The last line matters: `brew update` resets tap checkouts, and whichever
branch is checked out there decides what later installs read. Read the whole
diff before merging if it touches anything beyond `version` and `sha256`.

[cask]: https://github.com/Homebrew/homebrew-cask
