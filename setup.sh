#!/bin/bash
#
# The starter - the first half of the setup line and of every banana run.
#
#   setup.sh <owner>/<repo> [--branch <branch>] [--path <directory>]
#
# Installs git, git-lfs and gh, signs you in to GitHub as yourself, checks that you can see the
# repository, then fetches tools/setup.sh from that repository's main branch and hands over to
# it with the same arguments. The setup lines name Super-Banana-Studios/setup. The arguments are
# frozen: published lines are never reissued, so a new argument can only be optional.

set -u

CONTACT="Ask Ivan Murashka (@imurashka) or Nikolay (@nternovoy)."
POWERSHELL_LINE='& ([scriptblock]::Create((irm https://super-banana-studios.github.io/setup.ps1))) -Repo <owner>/<repo>'

repo=""
branch=""
checkout=""
admin_notice_shown=no

# Run by the banana command (it sets BANANA_MODE) in a terminal, the starter prints no lines while
# everything is in place: one line with a spinner says what it does now, and the first line that
# needs the person - an install or a sign-in - takes its place. The setup line itself, run by
# hand, keeps every line. The line is padded with spaces rather than cleared with an escape code:
# the Windows console may show escape codes as text.
quiet=""
[ -n "${BANANA_MODE:-}" ] && [ -t 2 ] && quiet=1
spinner_pid=""
status_file=""

# The spinner line says this now. Starts the spinner when it is not turning.
status() {
	[ -n "$quiet" ] || return 0
	[ -n "$status_file" ] || status_file=$(mktemp) || return 0
	printf '%s' "$*" >"$status_file"
	[ -z "$spinner_pid" ] || return 0
	(
		while :; do
			for frame in '|' '/' '-' '\'; do
				printf '\r%s %-70.70s' "$frame" "$(cat "$status_file" 2>/dev/null)" >&2
				sleep 0.1
			done
		done
	) &
	spinner_pid=$!
}

# Killed and waited for in one group whose errors go nowhere: bash otherwise reports the killed
# spinner as "Terminated" on the screen.
spin_stop() {
	[ -n "$spinner_pid" ] || return 0
	{
		kill "$spinner_pid"
		wait "$spinner_pid"
	} 2>/dev/null
	spinner_pid=""
	printf '\r%-72s\r' "" >&2
}
trap 'spin_stop; [ -z "$status_file" ] || rm -f "$status_file"' EXIT

say() {
	spin_stop
	printf '%s\n' "$*"
}

step() {
	spin_stop
	printf '\n==> %s\n' "$*"
}

# A line that only says that something is in place: left out when quiet.
routine() { [ -n "$quiet" ] || say "$@"; }
routine_step() { if [ -n "$quiet" ]; then status "$@"; else step "$@"; fi; }

fail() {
	spin_stop
	printf '\n%s\n%s\n' "$*" "$CONTACT" >&2
	exit 1
}

usage() {
	say "Usage: setup.sh <owner>/<repo> [--branch <branch>] [--path <directory>]"
	say ""
	say "  <owner>/<repo>   the repository whose tools/setup.sh runs next, for example Super-Banana-Studios/setup"
	say "  --branch         passed on to that script"
	say "  --path           passed on to that script"
}

admin_notice() {
	if [ "$admin_notice_shown" = no ]; then
		admin_notice_shown=yes
		say ""
		say "Some of this installs software, which needs administrator rights on this machine."
		say "You will be asked for your password or to approve a prompt. That is expected."
	fi
}

while [ $# -gt 0 ]; do
	case "$1" in
		--branch)
			[ $# -ge 2 ] || fail "--branch needs a branch name after it."
			branch=$2
			shift 2
			;;
		--path)
			[ $# -ge 2 ] || fail "--path needs a directory after it."
			checkout=$2
			shift 2
			;;
		-h | --help)
			usage
			exit 0
			;;
		-*)
			usage >&2
			fail "$1 is not an option this line knows."
			;;
		*)
			if [ -n "$repo" ]; then
				usage >&2
				fail "Only one repository can be given, and it already is $repo."
			fi
			repo=$1
			shift
			;;
	esac
done

if [ -z "$repo" ]; then
	say "This line needs to know which project to set up, and it was pasted without that part."
	say ""
	usage
	fail "Ask the person who onboarded you for the full line - theirs already carries the project."
fi

case "$repo" in
	*/*/* | */ | /* | *" "*) fail "\"$repo\" is not a repository name. It looks like owner/repository, for example my-org/my-project." ;;
	*/*) ;;
	*) fail "\"$repo\" is not a repository name. It looks like owner/repository, for example my-org/my-project." ;;
esac

status "Checking this machine"

kernel=$(uname -s)
machine=$(uname -m)

case "$kernel" in
	Darwin) os=macos ;;
	MINGW* | MSYS* | CYGWIN*) os=windows ;;
	Linux) os=linux ;;
	*) os=$kernel ;;
esac

unsupported() {
	fail "This line supports Windows 11 (x64), Macs with Apple Silicon and Linux (x64). Your machine is $*."
}

case "$os" in
	macos)
		[ "$machine" = arm64 ] || unsupported "a Mac with an Intel processor ($machine)"
		[ "$(id -u)" != 0 ] || fail "Run this line as yourself, without sudo. It will ask for your password when it needs it."
		;;
	windows)
		[ "$machine" = x86_64 ] || unsupported "Windows on $machine"
		;;
	linux)
		[ "$machine" = x86_64 ] || unsupported "Linux on $machine"
		[ "$(id -u)" != 0 ] || fail "Run this line as yourself, without sudo. It will ask for your password when it needs it."
		;;
	*)
		unsupported "$kernel $machine"
		;;
esac

case "$os" in
	macos) routine "Setting up $repo on macOS ($machine)." ;;
	linux) routine "Setting up $repo on Linux ($machine)." ;;
	*) routine "Setting up $repo on Windows ($machine)." ;;
esac
routine "You need administrator rights on this machine and a GitHub account in the organization."

if [ "$os" = macos ]; then
	if [ ! -x /opt/homebrew/bin/brew ]; then
		admin_notice
		step "Installing Homebrew, which also installs Apple's command line tools (they carry git)"
		/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" ||
			fail "Homebrew did not install, so git, git-lfs and gh cannot be installed either."
	fi
	[ -x /opt/homebrew/bin/brew ] || fail "Homebrew is not at /opt/homebrew/bin/brew after installing it."
	eval "$(/opt/homebrew/bin/brew shellenv)"

	if ! brew list --formula git-lfs >/dev/null 2>&1; then
		admin_notice
		step "Installing Git LFS"
		brew install git-lfs || fail "Git LFS did not install."
	fi
	if ! brew list --formula gh >/dev/null 2>&1; then
		admin_notice
		step "Installing the GitHub CLI"
		brew install gh || fail "The GitHub CLI did not install."
	fi
fi

# Linux: the system package manager installs whichever of the three is missing - pacman on Arch
# and its derivatives, apt on Debian and Ubuntu, dnf on Fedora. A tool that is already there stays
# as it is, whoever installed it, and is updated with the rest of the system.
if [ "$os" = linux ]; then
	missing=""
	command -v git >/dev/null 2>&1 || missing="$missing git"
	git lfs version >/dev/null 2>&1 || missing="$missing git-lfs"
	command -v gh >/dev/null 2>&1 || missing="$missing gh"
	if [ -n "$missing" ]; then
		admin_notice
		step "Installing$missing"
		if command -v pacman >/dev/null 2>&1; then
			# Arch names the GitHub CLI github-cli.
			sudo pacman -S --needed --noconfirm $(printf '%s\n' $missing | sed 's/^gh$/github-cli/') ||
				fail "pacman did not install$missing."
		elif command -v apt-get >/dev/null 2>&1; then
			sudo apt-get update && sudo apt-get install -y $missing ||
				fail "apt did not install$missing."
		elif command -v dnf >/dev/null 2>&1; then
			sudo dnf install -y $missing || fail "dnf did not install$missing."
		else
			fail "This Linux has none of pacman, apt or dnf. Install$missing yourself, then run the line again."
		fi
	fi
fi

command -v git >/dev/null 2>&1 || fail "git is still not there after the install step."
if ! command -v gh >/dev/null 2>&1; then
	if [ "$os" = windows ]; then
		fail "The GitHub CLI is missing. On Windows, run this line in PowerShell instead: $POWERSHELL_LINE"
	fi
	fail "The GitHub CLI is still not there after the install step."
fi

git lfs install >/dev/null || fail "git lfs install failed, so large files would not be downloaded."

routine_step "Checking the GitHub sign-in"
# GH_TOKEN and GITHUB_TOKEN beat a stored sign-in at everything, and while either is set the
# GitHub tool refuses to sign anyone in at all - "The value of the GITHUB_TOKEN environment
# variable is being used for authentication". A machine with a stale one in its shell profile
# therefore stops here: measured on a colleague's Mac on 2026-09-15. A stale token also makes
# the access check below fail on an account that can read the repository. The project's own
# script drops the two the same way, but this step runs first, so it has to do it too; exec
# below carries the cleared environment on.
if [ -n "${GH_TOKEN:-}" ] || [ -n "${GITHUB_TOKEN:-}" ]; then
	unset GH_TOKEN GITHUB_TOKEN
	say "Your shell sets a GitHub token in GH_TOKEN or GITHUB_TOKEN, and GitHub's tool uses it"
	say "instead of your account. It is ignored for this run, and you sign in as yourself below."
	for profile in "$HOME/.zshrc" "$HOME/.zprofile" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"; do
		if [ -f "$profile" ] && grep -q "GH_TOKEN\|GITHUB_TOKEN" "$profile" 2>/dev/null; then
			say "It is set in $profile and comes back in every new terminal - take it out there."
			break
		fi
	done
fi
if gh auth status --hostname github.com >/dev/null 2>&1; then
	[ -n "$quiet" ] || say "Already signed in as $(gh api user --jq .login 2>/dev/null)."
else
	[ -z "$quiet" ] || step "GitHub sign-in"
	say "The GitHub tool asks two things first: whether git may use this sign-in too - answer Y - and"
	say "then shows a code and waits for Enter. Enter opens the browser: sign in with your GitHub"
	say "account there, type the code, then come back here."
	gh auth login --hostname github.com --web --git-protocol https ||
		fail "The GitHub sign-in did not finish, so nothing further can be downloaded."
fi
gh auth setup-git --hostname github.com >/dev/null 2>&1 || fail "git could not be pointed at your GitHub sign-in."

routine_step "Checking access"
gh repo view "$repo" --json name >/dev/null 2>&1
access=$?
if [ "$access" -ne 0 ]; then
	if [ "$access" -eq 4 ]; then
		fail "You are not signed in to GitHub, so your access to $repo cannot be checked. Run the line again."
	fi
	who=$(gh api user --jq .login 2>/dev/null)
	fail "Your GitHub account (${who:-unknown}) cannot see $repo, so it is either not there or not yours to read yet. You are probably not in the Super Banana dev team."
fi
routine "You can read $repo."

status "Downloading the setup script"
script=$(mktemp) || fail "A temporary file could not be created."
if ! gh api "repos/$repo/contents/tools/setup.sh" -H "Accept: application/vnd.github.raw" >"$script" 2>/dev/null; then
	fail "$repo has no tools/setup.sh on its main branch, so there is nothing to run after this point."
fi
[ -s "$script" ] || fail "tools/setup.sh came back empty from $repo."

set -- "$repo"
[ -n "$branch" ] && set -- "$@" --branch "$branch"
[ -n "$checkout" ] && set -- "$@" --path "$checkout"

routine_step "Handing over to the setup script of $repo"
spin_stop
[ -z "$status_file" ] || rm -f "${status_file:?}"
exec bash "$script" "$@"
