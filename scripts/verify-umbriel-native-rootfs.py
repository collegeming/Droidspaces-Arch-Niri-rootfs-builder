"""Verify the final pure-native Arch+Umbriel rootfs archive (no niri)."""
import re
import sys
import tarfile
import tomllib


def require(ok, message):
    if not ok:
        raise SystemExit(f"Umbriel native rootfs: {message}")


def verify(archive_path, user, preferences):
    share = 'usr/local/share/droidspaces/'
    system = 'etc/systemd/system/'
    wants = system + 'multi-user.target.wants/'
    native_unit = system + 'umbriel-native-session.service'
    profile = 'opt/umbriel-native/profiles/zc3/'
    required = {
        'container.config', 'etc/droidspaces-desktop.conf',
        'usr/bin/umbriel', 'usr/bin/Xwayland', 'usr/bin/kitty', 'usr/bin/noctalia',
        'usr/lib/mark-shot/mark-shot',
        'usr/local/libexec/umbriel-p0/libumbriel-card0-render-node.so',
        share + 'umbriel-keybinds.toml',
        profile + 'bin/umbriel', profile + 'lib/libwlroots-0.20.so',
        profile + 'lib/libdisplay_producer.so',
        profile + 'icds/desktop/icd.json', profile + 'icds/desktop/libvulkan_droidbridge.so',
        profile + 'icds/hook-fixed/icd.json', profile + 'icds/hook-fixed/libvulkan_droidbridge.so',
        profile + 'start', profile + 'xwayland', profile + 'desktop.toml',
        profile + '90-umbriel-dmabuf.conf', profile + 'noctalia.conf',
        native_unit,
        system + 'umbriel-native-session.service.d/60-arch-umbriel.conf',
        system + 'umbriel-native-session.service.d/90-umbriel-dmabuf.conf',
    }
    forbidden = {
        'usr/bin/niri-anland', 'usr/bin/niri', 'usr/local/bin/niri',
        'usr/local/bin/umbriel-p0-session', 'usr/local/bin/umbriel-nested',
        'usr/local/bin/umbriel-nested-shell',
        'usr/local/share/droidspaces/niri-default-config.kdl',
        'usr/local/share/droidspaces/umbriel-p1.toml',
        system + 'desktop-session.service',
        wants + 'desktop-session.service',
    }
    texts = {'container.config', 'etc/droidspaces-desktop.conf',
             share + 'umbriel-keybinds.toml', profile + 'desktop.toml',
             profile + '90-umbriel-dmabuf.conf', profile + 'start', profile + 'xwayland',
             system + 'umbriel-native-session.service.d/90-umbriel-dmabuf.conf'}
    if preferences:
        required |= {share + 'umbriel-preferences.toml',
                     f'home/{user}/.config/umbriel/preferences.toml'}
        texts |= {share + 'umbriel-preferences.toml',
                  f'home/{user}/.config/umbriel/preferences.toml'}
    seen, data, links = set(), {}, {}
    with tarfile.open(archive_path, mode='r:xz') as archive:
        first = archive.next()
        require(first.name.removeprefix('./') == 'container.config',
                'container.config must come first')
        for item in archive:
            name = item.name.removeprefix('./')
            require(name not in seen, f'duplicate {name}')
            seen.add(name)
            if item.issym():
                links[name] = item.linkname
            if name in forbidden:
                raise SystemExit(f"Umbriel native rootfs: forbidden niri/P1 path: {name}")
            if name not in required:
                continue
            require(item.isfile() and item.size, f'not a regular nonempty file: {name}')
            if name in texts:
                require(item.size <= 1024 * 1024, f'oversized config: {name}')
                data[name] = archive.extractfile(item).read().decode('utf-8')
    require(not required - seen, f'missing {sorted(required - seen)}')
    require(links.get(wants + 'umbriel-native-session.service') == '/' + native_unit,
            'native service is not enabled')
    require(links.get('opt/umbriel-native/current', '').startswith('releases/'),
            'current profile release link missing')
    require({'enable_anland=1', 'enable_gpu_mode=1'} <= set(data['container.config'].splitlines()),
            'Anland or GPU mode missing')
    require({'DESKTOP=umbriel', 'DISPLAY_BACKEND=anland-wayland'} <= set(
        data['etc/droidspaces-desktop.conf'].splitlines()), 'incorrect desktop selection')
    require('ExecStart=/opt/umbriel-native/profiles/zc3/start' in
            data[system + 'umbriel-native-session.service.d/90-umbriel-dmabuf.conf'],
            'zc3 drop-in does not start the profile')
    configs = {n: tomllib.loads(s) for n, s in data.items() if n.endswith('.toml')}
    keybinds = tomllib.loads(data[share + 'umbriel-keybinds.toml'])['keybinds']
    require(keybinds.get('F1', {}).get('action') == 'spawn /usr/bin/mark-shot',
            'missing F1 mark-shot capture')
    require(keybinds.get('F3', {}).get('action') == 'spawn /usr/bin/mark-shot --pin-clipboard',
            'missing F3 mark-shot pin')
    desktop = configs[profile + 'desktop.toml']
    require(desktop['output']['ANLAND-1']['scale'] == 2.0, 'native output scale is not 2.0')
    require('/usr/local/share/droidspaces/umbriel-preferences.toml' in
            desktop['include']['optional']['files'], 'managed preference include missing')
    require('~/.config/umbriel/preferences.toml' in
            desktop['include']['optional']['files'], 'user preference include missing')
    if preferences:
        prefs = configs[share + 'umbriel-preferences.toml']
        require(prefs['layout']['scrolling']['default_extent_fraction'] == 0.5,
                'half-screen preference missing')
        require(prefs['input']['tiled_edge_resize'] is True,
                'tiled edge resize preference missing')
    print(f"PASS: pure native Arch+Umbriel (no niri), zc3 scale=2, "
          f"native autostart, preferences={preferences}")


if __name__ == '__main__':
    if len(sys.argv) != 4:
        raise SystemExit('usage: verify-umbriel-native-rootfs.py <archive> <user> <true|false>')
    user, prefs = sys.argv[2], sys.argv[3]
    require(prefs in {'true', 'false'}, 'expected boolean preference switch')
    verify(sys.argv[1], user, prefs == 'true')
