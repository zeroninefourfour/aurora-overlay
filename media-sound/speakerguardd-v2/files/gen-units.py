#!/usr/bin/env python3
# Run from the source root by speakerguardd-v2's src_prepare: write the upstream
# units under their -v2 names with the programs where this package installs
# them, and fail when a unit no longer has the shape the package relies on.
# Taken from alarm-aurora's packages/speakerguardd-v2/PKGBUILD (prepare()).
import re
from pathlib import Path
lx = '/usr/lib/speakerguardd-v2'
units = ['speakerguardd.service', 'speakerguardd-provision.service', 'speakerguardd-selfcheck.service',
         'speakerguardd-switchtest.service', 'speakerguardd-seat.service', 'speakerguardd-seat.path', 'speakerguardd-session.service', 'speakerguardd-graph.service',
         'speakerguardd-sleep.service', 'speakerguardd-mic.service']
for u in units:
    s = Path('packaging/systemd', u).read_text()
    s = s.replace('/usr/libexec/speakerguardd/', lx + '/').replace('ExecStart=/usr/bin/speakerguardd ', f'ExecStart={lx}/speakerguardd ')
    s = re.sub(r'\bspeakerguardd(-[a-z]+)?\.(service|path)\b', r'speakerguardd-v2\1.\2', s)
    for line in s.splitlines():
        if line.startswith(('OnFailure=', 'OnSuccess=')) or 'speakersafetyd' in line or line.endswith('=speakerguardd.service') \
                or '/usr/libexec/' in line:
            raise SystemExit(f'{u}: a speakerguardd 1.0 unit chains to or names another daemon, or a path was not moved: {line}')
    Path(u.replace('speakerguardd', 'speakerguardd-v2', 1)).write_text(s)
def must(f, *lines):
    have = Path(f).read_text().splitlines()
    for l in lines:
        if l not in have:
            raise SystemExit(f'{f}: missing {l!r}')
must('speakerguardd-v2.service', f'ExecStart={lx}/speakerguardd $SGV2_ARGS',
     'Requires=speakerguardd-v2-provision.service speakerguardd-v2-selfcheck.service', f'ExecCondition={lx}/speakerguardd-gate v2')
must('speakerguardd-v2-selfcheck.service', 'Requires=speakerguardd-v2-provision.service', f'ExecCondition={lx}/speakerguardd-gate prepare',
     f'ExecStartPost={lx}/speakerguardd-provision activate --graph-unit speakerguardd-v2-graph.service')
# The switch test runs after login, before the supervisor (speakerguardd#102).
must('speakerguardd-v2.service', 'Requires=speakerguardd-v2-switchtest.service', 'After=speakerguardd-v2-switchtest.service')
must('speakerguardd-v2-selfcheck.service', f'ExecStart={lx}/speakerguardd-selfcheck run --defer --params ${{SGV2_PARAMS}} -- $SGV2_TUNING')
must('speakerguardd-v2-switchtest.service', 'Requires=speakerguardd-v2-selfcheck.service',
     'After=speakerguardd-v2-selfcheck.service systemd-user-sessions.service', 'Before=speakerguardd-v2.service',
     f'ExecCondition={lx}/speakerguardd-selfcheck pending',
     f'ExecStartPost={lx}/speakerguardd-provision activate --graph-unit speakerguardd-v2-graph.service',
     f'ExecStopPost={lx}/speakerguardd-selfcheck pending --clear')
must('speakerguardd-v2-provision.service', 'Before=speakerguardd-v2-selfcheck.service speakerguardd-v2.service',
     f'ExecStart={lx}/speakerguardd-provision run', f'ExecCondition={lx}/speakerguardd-gate prepare')
must('speakerguardd-v2-seat.service', f'ExecStart={lx}/speakerguardd-provision seat --unit speakerguardd-v2.service',
     f'ExecCondition={lx}/speakerguardd-gate prepare')
must('speakerguardd-v2-seat.path', 'Unit=speakerguardd-v2-seat.service')
must('speakerguardd-v2-sleep.service', 'Before=sleep.target', f'ExecCondition={lx}/speakerguardd-gate v2',
     f'ExecStart={lx}/speakerguardd-provision sleep --unit speakerguardd-v2.service',
     f'ExecStop={lx}/speakerguardd-provision wake --unit speakerguardd-v2.service')
must('speakerguardd-v2-session.service', f'ExecCondition={lx}/speakerguardd-provision is-seat')
must('speakerguardd-v2-mic.service', f'ExecStart={lx}/speakerguardd-provision mic', 'Before=systemd-user-sessions.service')
mic = Path('speakerguardd-v2-mic.service').read_text()
if not re.search(r'^After=.*\bspeakerguardd-v2-provision\.service\b', mic, re.M) or re.search(r'^ExecCondition=', mic, re.M):
    raise SystemExit('speakerguardd-v2-mic.service: must follow provisioning and carry no speaker gate')
# The kernel's "Speaker Protection" lock and lease writes need CAP_SYS_ADMIN.
if not re.search(r'^CapabilityBoundingSet=.*\bCAP_SYS_ADMIN\b', Path('speakerguardd-v2.service').read_text(), re.M):
    raise SystemExit('speakerguardd-v2.service: CapabilityBoundingSet lacks CAP_SYS_ADMIN')
