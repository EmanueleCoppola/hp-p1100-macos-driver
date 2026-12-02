#!/usr/bin/env python3
"""Check packaging/p1100.ppd with CUPS and compare its raster with HP's PPD.

The DMG ships its own PPD instead of generating one on the target, so this is the check that
the packaged file describes the same device: paper sizes, imageable areas, resolutions, duplex,
colour space and media types all have to reach the CUPS raster identically. The source PPD is
read from this Mac when it exists; on a machine without HP's PPD the script reports that the
comparison is unavailable rather than pretending it passed.
"""

import filecmp
import gzip
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
OURS = os.path.join(REPO, 'packaging/p1100.ppd')
FIXTURE = os.path.join(REPO, 'fixtures/inputs/text-1p.txt')
SOURCES = [
    '/etc/cups/ppd/HP_LaserJet_Professional_P1102.ppd',
    '/Library/Printers/PPDs/Contents/Resources/hp1100.ppd.gz',
]
CASES = [
    [],
    ['PageSize=A4'],
    ['PageSize=Legal'],
    ['PageSize=A5'],
    ['PageSize=Executive'],
    ['Resolutions=600x600dpi'],
    ['MediaType=Heavy111-130g'],
]


def raster(ppd, options, destination):
    command = ['/usr/sbin/cupsfilter', '-m', 'application/vnd.cups-raster', '-p', ppd]
    for option in options:
        command += ['-o', option]
    command.append(FIXTURE)
    with open(destination, 'wb') as output:
        proc = subprocess.run(command, stdout=output, stderr=subprocess.PIPE)
    if proc.returncode:
        raise SystemExit('cupsfilter failed:\n' + proc.stderr.decode('utf-8', 'replace'))
    return destination


def main():
    source = next((path for path in SOURCES if os.path.exists(path)), None)
    if source is None:
        print('no HP P1100 PPD on this machine; packaged PPD comparison skipped')
        return 0

    report = subprocess.run(['/usr/bin/cupstestppd', '-I', 'filters', '-I', 'profiles', OURS],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    output = report.stdout.decode('utf-8', 'replace')
    failures = [line for line in output.splitlines() if '**FAIL**' in line]
    if failures:
        raise SystemExit('\n'.join(failures))

    work = tempfile.mkdtemp(prefix='p1100-packaged-ppd.')
    try:
        hp = os.path.join(work, 'hp.ppd')
        if source.endswith('.gz'):
            with gzip.open(source, 'rb') as compressed, open(hp, 'wb') as plain:
                shutil.copyfileobj(compressed, plain)
        else:
            shutil.copyfile(source, hp)

        for index, options in enumerate(CASES):
            a = raster(hp, options, os.path.join(work, 'hp.%d.raster' % index))
            b = raster(OURS, options, os.path.join(work, 'ours.%d.raster' % index))
            if os.path.getsize(a) != os.path.getsize(b) or not filecmp.cmp(a, b, shallow=False):
                raise SystemExit('raster differs for %s' % (options or ['defaults']))
        print('packaged PPD: %d raster comparisons identical, cupstestppd PASS' % len(CASES))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
