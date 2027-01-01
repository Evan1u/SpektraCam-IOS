#  project-files.sh — sourced by the install and release scripts. gen-project.py writes the signer's own ids into
#  files that are in git; this puts those files back afterwards, so no id gets committed and `git pull` keeps working.
PROJECT_FILES=(ios/SpektraLab/Info.plist ios/SpektraLab/SpektraLab.entitlements
               ios/ShareExtension/ShareExtension.entitlements ios/SpektraLab.xcodeproj)

guard_project_files() {
  if [ -n "$(git status --porcelain -- "${PROJECT_FILES[@]}")" ]; then
    echo "These files have local changes, which this script would overwrite. Commit or undo them first:" >&2
    git status --short -- "${PROJECT_FILES[@]}" >&2
    exit 1
  fi
  trap 'git checkout -q -- "${PROJECT_FILES[@]}"' EXIT
}
