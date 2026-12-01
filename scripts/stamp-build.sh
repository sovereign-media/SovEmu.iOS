#!/bin/sh
# Stamps the built app's Info.plist with the commit it was built from, as SovEmu.Android's build
# puts BuildConfig.GIT_SHA: no client ships a container, so the app itself has to say which build
# it is. The Account screen's App version reads it back through SovEmuKit's `ClientBuild`
# (`0.1.0 (abc1234)`), beside the server's version and revision.
#
# Run by Xcode as the TV target's "Stamp build provenance" phase (project.yml), after the
# Info.plist is processed and before code signing. The version is project.yml's MARKETING_VERSION;
# this writes the commit only:
#
#   SovEmuGitSha   GITHUB_SHA when set (CI), else git's HEAD, with -dirty when tracked files had
#                  uncommitted changes; empty outside a git checkout.
set -eu

plist="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
[ -f "$plist" ] || { echo "stamp-build: no Info.plist at $plist" >&2; exit 1; }
cd "${SRCROOT}"

if [ -n "${GITHUB_SHA:-}" ]; then
	sha=$GITHUB_SHA
elif sha=$(git rev-parse HEAD 2>/dev/null); then
	git diff --quiet HEAD -- 2>/dev/null || sha="$sha-dirty"
else
	sha=""
fi

# Unstamped, the key stays as project.yml writes it: empty, which the app shows as no commit.
[ -n "$sha" ] || { echo "stamp-build: no commit known"; exit 0; }
/usr/libexec/PlistBuddy -c "Set :SovEmuGitSha $sha" "$plist" 2>/dev/null \
	|| /usr/libexec/PlistBuddy -c "Add :SovEmuGitSha string $sha" "$plist"
echo "stamp-build: SovEmuGitSha=$sha"
