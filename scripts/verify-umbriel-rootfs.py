"""Check the final P1 tar stream without extracting or running rootfs files."""
import re
import sys
import tarfile
import tomllib
from pathlib import Path


def require(ok, message):
    if not ok:
        raise SystemExit(f"Umbriel rootfs: {message}")


def verify(stream, user, autostart, preferences):
    share = 'usr/local/share/droidspaces/'
    system = 'etc/systemd/system/'
    wants = system + 'multi-user.target.wants/'
    service = 'desktop-session.service'
    p1 = share + 'umbriel-p1.toml'
    keys = share + 'umbriel-keybinds.toml'
    homes = ('home/' + user, 'etc/skel')
    outer = [home + '/.config/niri/config.kdl' for home in homes]
    desktop = 'etc/droidspaces-desktop.conf'
    manifest = 'var/lib/droidspaces-preferences/manifest.env'
    texts = {'container.config', desktop, p1, keys, *outer}
    if preferences:
        texts.add(manifest)
        texts.add(share + 'umbriel-preferences.toml')
        texts.update(home + '/.config/umbriel/preferences.toml' for home in homes)
    executables = {'usr/bin/umbriel', 'usr/bin/niri-anland',
                   'usr/bin/kitty', 'usr/bin/nemo', 'usr/bin/noctalia', 'usr/bin/wayland-info',
                   'usr/local/bin/start-desktop-session', 'usr/local/bin/umbriel-nested',
                   'usr/local/bin/umbriel-nested-shell', 'usr/local/bin/umbriel-p0-session',
                   'usr/lib/mark-shot/mark-shot'}
    required = texts | executables | {'usr/local/libexec/umbriel-p0/libumbriel-card0-render-node.so'}
    if autostart:
        required.add(system + service)
    seen, data = set(), {}
    with tarfile.open(fileobj=stream, mode='r|', bufsize=1024 * 1024) as archive:
        for i, item in enumerate(archive):
            name = item.name.removeprefix('./')
            require(i or name == 'container.config', 'container.config must come first')
            require(name != wants + 'umbriel-native-session.service', 'native autostart conflicts with P1')
            if name != wants + service and name not in required:
                continue
            require(name not in seen, f'duplicate {name}')
            seen.add(name)
            if name == wants + service:
                require(item.issym() and item.linkname == '/' + system + service, 'bad P1 service link')
                continue
            require(item.isfile() and item.size, f'not a regular nonempty file: {name}')
            if name in executables:
                require(item.mode & 0o001, f'not executable by desktop user: {name}')
            if name in texts:
                require(item.size <= 1024 * 1024, f'oversized config: {name}')
                data[name] = archive.extractfile(item).read().decode('utf-8')
    # Drain tar padding so the upstream decoder verifies the XZ footer.
    while stream.read(1024 * 1024):
        pass
    require(not required - seen, f'missing {sorted(required - seen)}')
    require((wants + service in seen) == autostart, 'wrong desktop autostart')
    require({'enable_anland=1', 'enable_gpu_mode=1'} <= set(data['container.config'].splitlines()),
            'Anland or GPU mode missing')
    require({'DESKTOP=umbriel', 'DISPLAY_BACKEND=anland-wayland'} <= set(data[desktop].splitlines()),
            'incorrect desktop selection')
    if preferences:
        require(re.search(r'(?m)^PREFERENCES_APPLIED_STEPS=.*\bumbriel\b', data[manifest]),
                'Umbriel preferences not applied')
    configs = {n: tomllib.loads(s) for n, s in data.items() if n.endswith('.toml')}
    for name in (p1, keys):
        source = Path(__file__).parent / 'umbriel' / Path(name).name
        require(configs[name] == tomllib.loads(source.read_text(encoding='utf-8')), f'stale {name}')
    require('/' + keys in configs[p1]['include']['files'], 'missing required keybind include')
    kb = configs[keys]['keybinds']
    require(kb.get('F1', {}).get('action') == 'spawn /usr/bin/mark-shot', 'missing F1 mark-shot capture')
    require(kb.get('F3', {}).get('action') == 'spawn /usr/bin/mark-shot --pin-clipboard',
            'missing F3 mark-shot pin')
    require(configs[p1]['output']['WL-1']['scale'] == 2, 'unexpected inner scale')
    for name in outer:
        text = data[name]
        require(re.search(r'(?m)^output "anland-0" \{\s+scale 1\s*\}', text), f'wrong outer scale: {name}')
        require('match app-id="^wlroots$"' in text and 'open-fullscreen true' in text,
                f'missing fullscreen rule: {name}')
        require(not re.search(r'(?im)^\s*(?:Mod|Super)\+(?:T|Return|Shift\+Space)\s', text),
                f'outer desktop intercepts shortcuts: {name}')
    print(f"PASS: P1 scale 1/2, {len(configs[keys]['keybinds'])} shortcuts, "
          f"autostart={autostart}, preferences={preferences}")


if __name__ == '__main__':
    username, start, prefs = sys.argv[1:]
    require({start, prefs} <= {'true', 'false'}, 'expected boolean switches')
    verify(sys.stdin.buffer, username, start == 'true', prefs == 'true')
