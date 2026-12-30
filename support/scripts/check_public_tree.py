"""Offline checks for this fork. Never echo file contents, values or private paths."""
import argparse
import ipaddress
import re
import subprocess
import sys

BASE = "0ec50e5829e8cdb3e8b53379b25edccbdb42f47d"
PRIVATE = re.compile(
    r"(^|/)(?:\.env(?:\..*)?|secrets?|settings\.json|credentials(?:\..*)?|[^/]+\.(?:log|patch|diff|key|jks|p12|pfx|pem|keystore|sqlite3?|db|dmp|exe|msi))$"
    r"|^(?:support/airhandup|app/build|test|target|\.dart_tool)/"
    r"|(^|/)(?:airhandup-patch-check|account-server|node_modules|secrets?|\.git)(?:/|$)", re.I)
SENSITIVE = [
    ("private key", rb"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----"),
    ("credential", rb"\b(?:gh[pousr]_[A-Za-z0-9]{25,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[A-Z0-9]{16})\b"),
    ("URL credentials", rb"(?i)https?://[^/\s:@]+:[^/\s@]+@"),
    ("configured secret", rb"""(?i)\b(?:api[_-]?key|client[_-]?secret|access[_-]?token|password|bearer|refresh[_-]?token)\b['"]?\s*[:=]\s*['"][a-z0-9_.+/=-]{12,}"""),
    ("local path", rb"""(?i)(?<![a-z])(?:[a-z]:[\\/]+(?:users|documents and settings)[\\/]+[^\\/\s]+|[a-z]:[\\/]+(?:[^\\/\s]+[\\/]+){2,}localsendup[\\/]|/(?:Users|home)/[a-z0-9_.-]+/)"""),
    ("backend assignment", rb"""(?i)\b(?:relay|account|signal(?:ing)?|turn|stun|backend)[_-]?(?:host|server|url|endpoint|addr(?:ess)?)\b['"]?\s*[:=]\s*['"][a-z0-9:/.-]+[.:][a-z0-9]+"""),
    ("companion config", rb"(?i)\bairhand(?:up)?[_-](?:server|relay|account|signal|api|stun|turn|token|secret|key|url)[a-z0-9_]*\b"),
]
BRIDGE = {"app/lib/provider/network/online_session.dart", "app/lib/util/native/airhand.dart", "app/windows/runner/airhand_bridge.cpp", "app/lib/widget/online_panel.dart"}


def path_issue(path):
    path = path.lower()
    if PRIVATE.search(path):
        return "private file"
    if 'airhand' in path and path not in BRIDGE and path not in {
            'support/tests/airhand_boundary_test.cpp', 'app/test/unit/util/airhand_boundary_test.dart'}:
        return "unexpected companion file"


def content_issue(path, data):
    for reason, pattern in SENSITIVE:
        if re.search(pattern, data):
            return reason
    if path.lower() in BRIDGE:
        # The only permitted external link in the bridge is the public download
        # page. No backend endpoints or networking libraries belong here.
        if re.search(rb"(?i)(?:https?|wss?|quic|tcp|udp|stun|turn)://|dart:developer|(?:package:http/|HttpClient\(|Socket\.connect|WinHttp|InternetOpen)", data):
            return "network access in local bridge"
        for value in re.findall(rb"""['"]([a-z0-9_-]+(?:\.[a-z0-9_-]+)+)['"]""", data, re.I):
            if value.lower() not in (b'airhand.exe', b'127.0.0.1', b'air.wole110.me'):
                return "unexpected host in local bridge"
    return None


def added_issue(data):
    # Inspect just additions here to avoid upstream license and fixture text.
    for line in data.splitlines():
        if not line.startswith(b'+') or line.startswith(b'+++ '):
            continue
        for raw in re.findall(rb"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])", line):
            try:
                ip = ipaddress.ip_address(raw.decode("ascii"))
            except ValueError:
                continue
            if ip.is_global and not ip.is_multicast:
                return "public IP literal"
    return None


def git(*args):
    return subprocess.check_output(['git', *args], stderr=subprocess.DEVNULL)


def scan(target=None):
    spec = [BASE, target] if target else ['--cached', BASE]
    common = ['--no-ext-diff', '--no-textconv', '--no-renames', '--diff-filter=ACMRT', *spec, '--']
    names = git('diff', '--name-only', '-z', *common).decode('utf-8').split('\0')
    issues = []
    blobs = []
    for name in filter(None, names):
        reason = path_issue(name)
        if reason or '\n' in name or '\r' in name:
            issues.append(reason or 'invalid path')
            continue
        blobs.append((name, f"{target or ''}:{name}"))
    # Batch reads work on staged blobs even if the worktree was edited again.
    if blobs:
        proc = subprocess.run(['git','cat-file','--batch'], input=''.join(x + '\n' for _,x in blobs).encode(),
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True)
        pos = 0
        for name, _ in blobs:
            header = proc.stdout.index(b'\n', pos)
            _, kind, size = proc.stdout[pos:header].split()
            if kind != b'blob':
                raise ValueError('unexpected object')
            start = header + 1
            pos = start + int(size) + 1
            reason = content_issue(name, proc.stdout[start:pos-1])
            if reason:
                issues.append(reason)
    reason = added_issue(git('diff','-U0', *common))
    if reason:
        issues.append(reason)
    return issues


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--head', action='store_true')
    parser.add_argument('--pre-push', action='store_true')
    args = parser.parse_args()
    if args.pre_push:
        targets = set()
        for line in sys.stdin:
            _, local, _, _ = line.split()
            if not local.strip('0'):
                continue
            # Inspect every fork commit, including material removed in later commits.
            for commit in git('rev-list', local, '^' + BASE).decode().splitlines():
                if content_issue('', git('show','-s','--format=%B',commit)):
                    sys.exit('Public tree blocked. Sensitive commit message.')
                targets.add(commit)
    else:
        targets = ['HEAD' if args.head else None]
    for target in targets:
        issues = scan(target)
        if issues:
            print('Public tree blocked. Categories:', ', '.join(sorted(set(issues))), file=sys.stderr)
            return 1
    print('Public tree check passed.')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.CalledProcessError):
        sys.exit("Public tree check incomplete. Verify the checkout and fork base.")
