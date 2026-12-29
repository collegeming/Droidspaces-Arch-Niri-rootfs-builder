#!/usr/bin/env bash
# Exercise the packaged installers against disposable roots. Never start a unit.
set -euo pipefail
archive=$(realpath "${1:?stage archive required}")
src=$(realpath "${2:?scripts/umbriel directory required}")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
root=$work/root
base=$root/opt/umbriel-native
share=$root/usr/local/share/droidspaces
units=$root/etc/systemd/system
user=$root/home/tester/.config/umbriel
mkdir -p "$share" "$units" "$user" "$root/usr/bin" "$work/bundle"
tar -xzf "$archive" --no-same-owner -C "$work/bundle"
stages=("$work"/bundle/*)
[[ ${#stages[@]} == 1 ]]
stage=${stages[0]}
deploy=$stage/deploy
sha=$(sha256sum "$archive" | cut -d' ' -f1)
install_stage() {
    UMBRIEL_NATIVE_STAGE_SHA256=$2 bash "$deploy/install-native-stage.sh" "$1" --root "$root" > "$work/install.log"
}
reject() {
    local reason=$1
    shift
    if "$@" 2> "$work/error"; then echo "unexpected success: $reason" >&2; exit 1; fi
    grep -Fq "$reason" "$work/error" || { cat "$work/error" >&2; exit 1; }
    echo "PASS: rejected $reason"
}

for file in "$units/desktop-session.service" "$root/usr/bin/umbriel" \
    "$share/umbriel-preferences.toml" "$user/preferences.toml" "$share/umbriel-p1.toml"; do
    echo "fixture: $file" > "$file"
    sha256sum "$file" >> "$work/preserved"
done
install_stage "$archive" "$sha"
first=releases/${sha:0:16}
[[ $(readlink "$base/current") == "$first" ]]
session=$base/current/deploy/install-native-session.sh
echo '# different P1 keys' > "$share/umbriel-keybinds.toml"
reject 'conflicting P1 keybindings' bash "$session" --root "$root"
[[ ! -e $root/etc/umbriel-native-desktop.toml && ! -e $units/umbriel-native-session.service ]]
grep -Fxq '# different P1 keys' "$share/umbriel-keybinds.toml"
rm "$share/umbriel-keybinds.toml"
for i in 1 2; do
    bash "$session" --root "$root"
    install_stage "$archive" "$sha"
    [[ $(readlink "$base/current") == "$first" ]]
    cmp "$deploy/umbriel-keybinds.toml" "$share/umbriel-keybinds.toml"
    cmp "$deploy/umbriel-native-desktop.toml" "$root/etc/umbriel-native-desktop.toml"
    cmp "$deploy/umbriel-native-session.service" "$units/umbriel-native-session.service"
    cmp "$deploy/umbriel-native-desktop" "$root/usr/local/bin/umbriel-native-desktop"
    [[ -x $root/usr/local/bin/umbriel-native-desktop && ! -e $units/multi-user.target.wants ]]
done
bash "$src/native/install-native-session.sh" --root "$work/from-source"
cmp "$work/from-source/usr/local/share/droidspaces/umbriel-keybinds.toml" "$share/umbriel-keybinds.toml"
[[ ! -e $work/from-source/usr/local/share/droidspaces/umbriel-preferences.toml ]]
cp -a "$deploy" "$work/incomplete"
rm "$work/incomplete/umbriel-keybinds.toml"
reject 'missing' bash "$work/incomplete/install-native-session.sh" --root "$work/missing"
[[ ! -e $work/missing ]]
reject 'archive SHA-256 mismatch' install_stage "$archive" invalid

# Create a second, independently checksummed release and select the first again.
echo '# test' >> "$stage/etc/umbriel-smoke.toml"
pack() { tar -czf "$work/second.tgz" -C "$work/bundle" "${stage##*/}"; }
pack
reject 'stage checksum verification failed' install_stage "$work/second.tgz" "$(sha256sum "$work/second.tgz" | cut -d' ' -f1)"
[[ $(readlink "$base/current") == "$first" ]]
(cd "$stage"; awk '{print $2}' SHA256SUMS | xargs sha256sum > updated; mv updated SHA256SUMS)
pack
second=$(sha256sum "$work/second.tgz" | cut -d' ' -f1)
install_stage "$work/second.tgz" "$second"
[[ $second != "$sha" && $(readlink "$base/current") == releases/${second:0:16} ]]
touch "$base/$first/extra"
reject 'existing release differs' install_stage "$archive" "$sha"
[[ $(readlink "$base/current") == releases/${second:0:16} ]]
rm "$base/$first/extra"
install_stage "$archive" "$sha"
[[ $(readlink "$base/current") == "$first" && -d $base/releases/${second:0:16} ]]
sha256sum -c "$work/preserved"
echo 'PASS: A/A/B/A, P1 and preference sentinels, no service enabled'
