"""Start each disk with isolated NICs and ephemeral writes; inspect the serial console."""
from pathlib import Path
import os
import ipaddress
import re
import select
import subprocess
import sys
import time


def boot(disk, lan, efi, check_timer):
    firmware = 'UEFI' if efi else 'BIOS'
    args = ['qemu-system-x86_64', '-accel', 'tcg', '-cpu', 'max', '-smp', '2',
            '-m', '1024', '-display', 'none', '-monitor', 'none', '-serial', 'stdio',
            '-no-reboot', '-boot', 'order=c', '-drive',
            f'file={disk},format=vmdk,if=ide,snapshot=on',
            '-nic', 'user,model=e1000,restrict=on', '-nic', 'user,model=e1000,restrict=on']
    if efi:
        args += ['-bios', '/usr/share/OVMF/OVMF_CODE.fd']
    proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT)
    deadline = time.monotonic() + 240
    output = bytearray()
    sent = False
    last = 0
    try:
        while time.monotonic() < deadline:
            if select.select([proc.stdout], [], [], 1)[0]:
                data = os.read(proc.stdout.fileno(), 65536)
                if not data:
                    break
                output.extend(data)
                if os.environ.get('VM_DEBUG'):
                    sys.stdout.buffer.write(data)
                    sys.stdout.buffer.flush()
            if (b'VM_OK' in output and b'LAN_OK' in output and b'LUCI_OK' in output
                    and (not check_timer or b'TIMER_OK' in output)):
                print(f'{disk.name}: {firmware} boot, LAN {lan} and LuCI OK', flush=True)
                if check_timer:
                    print('Scheduled reboot installed and disabled on fresh boot', flush=True)
                return
            if b'Please press Enter' in output or b'root@' in output:
                if time.monotonic() - last > 6:
                    last = time.monotonic()
                    if not sent:
                        proc.stdin.write(b'\r')
                        sent = True
                    else:
                        # Split the success markers so terminal echo cannot satisfy checks.
                        cmd = (f'ip -4 addr show dev br-lan | grep -F "inet {lan}/" && echo LAN_""OK; '
                               'wget --content-on-error -O /tmp/vm.html http://127.0.0.1/cgi-bin/luci/; '
                               'head -c 170 /tmp/vm.html; grep -qi "luci_password" /tmp/vm.html '
                               '&& echo LUCI_""OK && echo VM_""OK\r')
                        if check_timer:
                            cmd += ('test -s /usr/share/luci/menu.d/luci-app-autoreboot.json && '
                                    'test -x /etc/init.d/autoreboot && '
                                    'test "$(uci -q get autoreboot.@schedule[0].enabled)" = 0 && '
                                    '! grep -q "#autoreboot_" /etc/crontabs/root 2>/dev/null '
                                    '&& echo TIMER_""OK\r')
                        proc.stdin.write(cmd.encode())
                    proc.stdin.flush()
        raise RuntimeError(f'{disk.name}: boot test failed: {output[-1200:]!r}')
    finally:
        proc.kill()
        proc.wait()


folder = Path(sys.argv[1])
address = re.search(r'^LAN_IP=(.+)$', (folder / 'router.conf').read_text(), re.M)
check_timer = 'CONFIG_PACKAGE_luci-app-autoreboot=y' in (folder / 'clean.diffconfig').read_text().splitlines()
for suffix in ('-combined.vmdk', '-combined-efi.vmdk'):
    disk, = folder.glob('*' + suffix)
    boot(disk, str(ipaddress.IPv4Address(address[1])) if address else '192.168.1.1', 'efi' in suffix, check_timer)
