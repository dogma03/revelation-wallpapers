#!/bin/sh
# Generated from revelation-core/tools/installer.sh.in. The two hashes are
# used only for missing dependencies. Local, committed checkouts take priority.
set -eu
key=wallpapers
core_revision=1fb23e705aaf22c2622296fdcafb04a28d593993
services_revision=
here=$(dirname "$(realpath "$0")")
parent=$(dirname "$here")
source_dir=$parent
owner=
offline=0
for arg in "$@"; do
    case "$arg" in
        --offline) offline=1 ;;
        --help|-h) echo "Usage: ./install.sh [--offline] [--plan] [--migrate] [--deps]"; exit 0 ;;
    esac
done
if [ -n "${REVELATION_SOURCE:-}" ]; then
    case "$REVELATION_SOURCE" in
        https://github.com/*) owner=${REVELATION_SOURCE#https://github.com/}; owner=${owner%/} ;;
        *) source_dir=$(realpath -e "$REVELATION_SOURCE"); offline=1 ;;
    esac
else
    origin=$(git -C "$here" remote get-url origin 2>/dev/null || :)
    owner=$(printf '%s\n' "$origin" | sed -En "s#^(https://github.com/|git@github.com:)([A-Za-z0-9-]+)/revelation-$key(\\.git)?/?\$#\\2#p")
fi
case "$owner" in *[!a-zA-Z0-9-]*|-*) echo 'Invalid repository owner' >&2; exit 2 ;; esac
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
fetch_dependency() {
    project=revelation-$1
    if [ -e "$source_dir/$project/.git" ]; then
        printf '%s\n' "$source_dir/$project"
        return
    fi
    if [ "$offline" = 1 ] || [ -z "$owner" ]; then
        printf 'Missing %s. Place it next to this repository or set REVELATION_SOURCE.\n' "$project" >&2
        exit 1
    fi
    path=$tmp/$project
    git init --quiet "$path" || exit 1
    GIT_TERMINAL_PROMPT=0 git -C "$path" -c protocol.file.allow=never fetch --quiet --no-tags \
        --depth=1 "https://github.com/$owner/$project.git" "$2" || exit 1
    test "$(git -C "$path" rev-parse FETCH_HEAD)" = "$2" || exit 1
    git -C "$path" -c advice.detachedHead=false checkout --quiet --detach "$2" || exit 1
    printf '%s\n' "$path"
}
core=$(fetch_dependency core "$core_revision")
services=
if [ -n "$services_revision" ]; then
    services=$(fetch_dependency services "$services_revision")
fi
python3 -IB "$core/standalone.py" --module-repo "$here" --module-id "$key" \
    --services-repo "$services" --bootstrap-dir "$tmp" --github-owner "$owner" "$@"
