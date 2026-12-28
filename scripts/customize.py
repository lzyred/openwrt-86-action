from pathlib import Path
import ipaddress

settings = dict(LAN_IP='', LAN_MASK='', DNS_SERVERS='')
for line in Path('../router.conf').read_text().splitlines():
    if not line.strip() or line.startswith('#'):
        continue
    key, value = line.split('=', 1)
    if key not in settings:
        raise ValueError(key)
    settings[key] = value.strip()
ip = settings['LAN_IP']
mask = settings['LAN_MASK']
servers = [str(ipaddress.IPv4Address(x)) for x in settings['DNS_SERVERS'].split()]
commands = ['set luci.main.mediaurlbase=/luci-static/argon']
# config_generate only creates interfaces when /etc/config/network is absent.
generator = Path('package/base-files/files/bin/config_generate').read_text()
overlay = Path('files/bin/config_generate')
if ip or mask:
    lan = ipaddress.IPv4Interface(f'{ip}/{mask}')
    if not lan.ip.is_private or lan.ip.is_loopback or lan.ip.is_link_local or lan.ip in (lan.network.network_address, lan.network.broadcast_address):
        raise ValueError('Invalid LAN address')
    marker = 'netm=${netmask:-"255.255.255.0"}'
    if generator.count(marker) != 1 or 'if [ ! -s /etc/config/network ]; then' not in generator:
        raise ValueError('Review network initialization before applying LAN defaults')
    override = f'if [ "$1" = lan ]; then ipad={lan.ip}; netm={lan.netmask}; fi'
    overlay.parent.mkdir(parents=True, exist_ok=True)
    overlay.write_text(generator.replace(marker, marker + '\n\t\t\t' + override))
    overlay.chmod(0o755)
elif overlay.exists() and 'if [ "$1" = lan ]; then ipad=' in overlay.read_text():
    overlay.unlink()
if servers:
    commands.extend(['set dhcp.@dnsmasq[0].noresolv=1'])
    commands.extend(f'add_list dhcp.@dnsmasq[0].server={s}' for s in servers)
    commands.append('commit dhcp')
commands.append('commit luci')
path = Path('files/etc/uci-defaults/zzzz-local-router')
path.parent.mkdir(parents=True, exist_ok=True)
reset = "uci -q delete dhcp.@dnsmasq[0].server || true" if servers else ""
path.write_text(f"#!/bin/sh\n{reset}\nuci -q batch <<'END_UCI'\n" + '\n'.join(commands) + '\nEND_UCI\n')
path.chmod(0o755)

theme = Path('feeds/luci/collections/luci-light/Makefile')
source = theme.read_text()
if '+luci-theme-bootstrap' in source:
    theme.write_text(source.replace('+luci-theme-bootstrap', '+luci-theme-argon'))
elif '+luci-theme-argon' not in source:
    raise ValueError('Unexpected luci-light dependencies')

# Keep the stock empty root field on fresh installs. Never reset a saved password.
defaults = Path('package/lean/default-settings/files/zzz-default-settings')
lines = defaults.read_text().splitlines(keepends=True)
injections = [line for line in lines if line.startswith("sed -i 's/root::") and '/etc/shadow' in line]
if injections:
    defaults.write_text(''.join(line for line in lines if line not in injections))
elif any('/etc/shadow' in line and 'root:' in line for line in lines):
    raise ValueError('Review unexpected root password initialization')
