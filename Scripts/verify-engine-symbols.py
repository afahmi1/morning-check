#!/usr/bin/env python3
"""Check the automatic Sleep Score engine's link surface.

Usage: verify-engine-symbols.py <linked binary or object file> [--write]

Pass the linked app binary (MorningCheck.app/MorningCheck, or MorningCheck.debug.dylib in a
Debug build); an optimized build may move engine calls out of AppleScoreEngine.o.

Every non-public iOS symbol the app references must be (1) weak, so a missing symbol can never
stop DayBreak from launching, and (2) listed in AppleScoreEngine.requiredSymbols, so the app
checks for it at run time before calling the engine. --write refreshes the list.
"""
import pathlib, re, subprocess, sys

SOURCE = pathlib.Path(__file__).resolve().parent.parent / 'Phone/Engine/AppleScoreEngine.swift'
# SleepHealth is entirely non-public. In HealthKit only the stubbed sleep-summary types are.
PRIVATE = re.compile(r'\$s11SleepHealth|\$s9HealthKit(15SleepDaySummary|8DayIndex|12SleepSession|8SleepDay)')
HEALTHKIT = re.compile(r'\$s9HealthKit')
BEGIN, END = '        // ENGINE-SYMBOLS-BEGIN\n', '        // ENGINE-SYMBOLS-END\n'

def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__); return 2
    lines = subprocess.check_output(['nm', '-m', '-u', sys.argv[1]], text=True).splitlines()
    found, strong = set(), []
    for line in lines:
        match = re.search(r'(_\$s\S+)', line)
        if not match: continue
        name, weak = match.group(1), 'weak external' in line
        # Any weak HealthKit reference comes from the stub module, so treat it as non-public too.
        if not (PRIVATE.search(name) or (weak and HEALTHKIT.search(name))): continue
        found.add(name.lstrip('_'))
        if not weak: strong.append(name)
    text = SOURCE.read_text()
    head, rest = text.split(BEGIN); body, tail = rest.split(END)
    listed = set(re.findall(r'"([^"]+)"', body))
    if '--write' in sys.argv:
        body = ''.join(f'        "{name}",\n' for name in sorted(found))
        SOURCE.write_text(head + BEGIN + body + END + tail)
        listed = found
        print(f'wrote {len(found)} symbols')
    problems = []
    if strong: problems.append(f'not weak-linked: {strong}')
    if found - listed: problems.append(f'referenced but not checked at run time: {sorted(found - listed)}')
    if listed - found: problems.append(f'listed but no longer referenced: {sorted(listed - found)}')
    if not found: problems.append('no engine symbols found in the object file')
    for problem in problems: print('FAIL', problem)
    if not problems: print(f'OK {len(found)} engine symbols: all weak-linked and all checked at run time')
    return 1 if problems else 0

sys.exit(main())
