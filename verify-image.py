"""Read the LEDE x86 partition table and check the entire gzip stream."""
import gzip
import subprocess
import tempfile
from contextlib import contextmanager
import struct
import sys
from pathlib import Path

image = Path(sys.argv[1])
expected = [int(value) * 2048 for value in sys.argv[2:]]
efi = image.name.endswith(('-efi.img.gz', '-efi.vmdk'))


@contextmanager
def raw_disk(path):
    if path.suffix == '.vmdk':
        with tempfile.TemporaryDirectory() as tmp:
            raw = Path(tmp) / 'disk.raw'
            subprocess.run(['qemu-img', 'convert', '-f', 'vmdk', '-O', 'raw', path, raw], check=True)
            with raw.open('rb') as stream:
                yield stream
    else:
        with gzip.open(path, 'rb') as stream:
            yield stream


with raw_disk(image) as stream:
    header = stream.read(34 * 512)
    if header[510:512] != b'\x55\xaa' or (header[512:520] == b'EFI PART') != efi:
        raise ValueError(f'Unexpected partition table: {image}')
    if efi:
        table, count, size = struct.unpack_from('<QII', header, 512 + 72)
        if count < 2 or size < 128:
            raise ValueError('Invalid GPT')
        parts = []
        for i in range(2):
            start, end = struct.unpack_from('<QQ', header, table * 512 + i * size + 32)
            parts.append((start, end - start + 1))
    else:
        parts = [struct.unpack_from('<II', header, 446 + 16 * i + 8) for i in range(2)]
    if [length for _, length in parts] != expected or not 0 < parts[0][0] <= parts[1][0] - parts[0][1]:
        raise ValueError(f'Unexpected partitions (512-byte sectors): {parts}')
    stream.seek(parts[1][0] * 512)
    if stream.read(4) != b'hsqs':
        raise ValueError('Missing SquashFS root partition')
    stream.seek(0, 2)
    if stream.tell() < sum(parts[1]) * 512:
        raise ValueError('Truncated disk image')
print(image.name, 'GPT' if efi else 'MBR', 'sector size 512')
for name, (start, length) in zip(('kernel', 'rootfs'), parts):
    print(name, 'start', start, 'sectors', length, 'MiB', length // 2048)
