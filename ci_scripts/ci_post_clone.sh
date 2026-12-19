#!/bin/sh
# Xcode Cloud runs this right after cloning. It recreates the two files
# that are gitignored (so they never land in GitHub) from the workflow's
# secret environment variables, and stamps a unique build number.
#
# Workflow environment variables (App Store Connect → Xcode Cloud →
# workflow → Environment, tick "Secret"):
#   GOOGLE_SERVICE_INFO_PLIST_BASE64  base64 of VastuTalks/GoogleService-Info.plist
#   OPENAI_API_KEY                    the key normally in Config/Secrets.xcconfig
set -e
cd "$CI_PRIMARY_REPOSITORY_PATH"

if [ -n "$GOOGLE_SERVICE_INFO_PLIST_BASE64" ]; then
  echo "$GOOGLE_SERVICE_INFO_PLIST_BASE64" | base64 --decode > VastuTalks/GoogleService-Info.plist
  echo "Wrote VastuTalks/GoogleService-Info.plist"
elif [ -f VastuTalks/GoogleService-Info.plist ]; then
  echo "Using VastuTalks/GoogleService-Info.plist from the repo"
else
  echo "error: GOOGLE_SERVICE_INFO_PLIST_BASE64 is not set — the app would ship without Firebase." >&2
  exit 1
fi

if [ -n "$OPENAI_API_KEY" ]; then
  printf 'OPENAI_API_KEY = %s\n' "$OPENAI_API_KEY" > Config/Secrets.xcconfig
  echo "Wrote Config/Secrets.xcconfig"
elif [ -f Config/Secrets.xcconfig ]; then
  echo "Using Config/Secrets.xcconfig from the repo"
else
  echo "warning: OPENAI_API_KEY is not set — Ananya will use canned replies."
fi

# App Store Connect needs every upload to have a new build number.
if [ -n "$CI_BUILD_NUMBER" ]; then
  sed -i '' "s/CURRENT_PROJECT_VERSION = [0-9]*;/CURRENT_PROJECT_VERSION = $CI_BUILD_NUMBER;/" VastuTalks.xcodeproj/project.pbxproj
  echo "Build number set to $CI_BUILD_NUMBER"
fi
