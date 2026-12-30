#!/usr/bin/env python3
"""Merge green bot pull requests across the managed repositories, one at a time per repo.

No model runs here: every decision is a check result, so a merge is reproducible from the
API. What is red goes to red.json for the repair agent; nothing here builds or runs the
repositories' own code, because this runner also holds homelab credentials.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BOT_NAME = 'homelab-infra'
BOT_EMAIL = 'homelab-infra@users.noreply.github.com'
# The repair agent's own pull requests carry this label and are merged like a bot's.
AI_LABEL = 'ai-maintenance'
# A PR whose branch already carries this many repair commits is left for a human.
MAX_REPAIRS = 3
# Each repository is its own repair session; the rest wait unmarked for the next sweep.
MAX_REPAIR_REPOS = 3
MARKER = '<!-- ai-repair-queued {} -->'
FAILED = {'failure', 'timed_out', 'cancelled', 'action_required', 'startup_failure', 'stale'}
REBASE_WAIT = 25 * 60
POLL = 30

DRY_RUN = os.environ.get('DRY_RUN', 'false') == 'true'


def gh(path, method='GET', fields=None, allow_404=False):
    cmd = ['gh', 'api', '-X', method, path]
    for key, value in (fields or {}).items():
        cmd += ['-f', f'{key}={value}']
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        if allow_404 and 'HTTP 404' in result.stderr:
            return None
        raise RuntimeError(f'gh api {method} {path}: {result.stderr.strip()[:300]}')
    return json.loads(result.stdout) if result.stdout.strip() else {}


def latest_by(items, key, order):
    latest = {}
    for item in items:
        name = item[key]
        if name not in latest or item[order] > latest[name][order]:
            latest[name] = item
    return list(latest.values())


def infrastructure_failure(full, run_id):
    """A job that failed before running any step is the platform, not the code: a spent
    Actions budget or a missing runner. No commit can fix it, so it is reported instead."""
    jobs = gh(f'repos/{full}/actions/runs/{run_id}/jobs?per_page=100').get('jobs', [])
    failed = [j for j in jobs if j.get('conclusion') in FAILED]
    return bool(failed) and all(not j.get('steps') for j in failed)


def check_state(full, sha, check_workflow):
    """Returns (state, failed_run_ids): none, pending, success, failure or blocked.

    Read from Actions workflow runs, not check runs: a fine-grained token cannot be granted
    checks:read, and every gate in these repositories, Sonar included, runs as a workflow.
    """
    found = gh(f'repos/{full}/actions/runs?head_sha={sha}&per_page=100')
    runs = latest_by([r for r in found.get('workflow_runs', []) if r['event'] != 'dynamic'],
                     'path', 'id')
    if not runs:
        return 'none', []
    if any(r['status'] != 'completed' for r in runs):
        return 'pending', []
    failed = [r['id'] for r in runs if r['conclusion'] in FAILED]
    if failed:
        if all(infrastructure_failure(full, rid) for rid in failed):
            return 'blocked', failed
        return 'failure', failed
    if check_workflow and not any(r['path'].endswith('/' + check_workflow) for r in runs):
        # Other workflows passed but the gate never ran on this commit.
        return 'none', []
    return 'success', []


def repo_variable(full, name):
    found = gh(f'repos/{full}/actions/variables/{name}', allow_404=True)
    return (found or {}).get('value') or None


def mergeable(full, number):
    for _ in range(6):
        pr = gh(f'repos/{full}/pulls/{number}')
        if pr.get('mergeable') is not None:
            return pr
        time.sleep(5)
    return pr


def already_queued(full, sha, what):
    comments = gh(f'repos/{full}/commits/{sha}/comments?per_page=100')
    return any(MARKER.format(what) in c['body'] for c in comments)


def repair_slot(full, red, log, what):
    if full in {item['repo'] for item in red} or len({item['repo'] for item in red}) < MAX_REPAIR_REPOS:
        return True
    log.append(f'- {what} red; repair deferred to the next sweep ({MAX_REPAIR_REPOS} repositories queued)')
    return False


def mark_queued(full, sha, what):
    """One repair attempt per failed commit: the marker is what stops an hourly run handing
    the same red commit to the model again while its fix is pending or after it gave up."""
    if not DRY_RUN:
        gh(f'repos/{full}/commits/{sha}/comments', 'POST',
           {'body': f'{MARKER.format(what)} Queued for the central repair agent.'})


def repair_commits(full, number):
    commits = gh(f'repos/{full}/pulls/{number}/commits?per_page=100')
    return sum(1 for c in commits if (c['commit']['author'] or {}).get('email') == BOT_EMAIL)


def ask_rebase(full, pr, log):
    if pr['user']['login'] != 'dependabot[bot]':
        log.append(f'- #{pr["number"]} needs its branch updated; not a Dependabot PR, left as is')
        return False
    if not DRY_RUN:
        gh(f'repos/{full}/issues/{pr["number"]}/comments', 'POST', {'body': '@dependabot rebase'})
    log.append(f'- #{pr["number"]} asked Dependabot to rebase')
    return True


def wait_for_new_head(full, pr, check_workflow, deadline):
    """After a rebase request: wait for Dependabot to push, then for the checks on it."""
    old = pr['head']['sha']
    while time.time() < deadline:
        time.sleep(POLL)
        fresh = gh(f'repos/{full}/pulls/{pr["number"]}')
        if fresh['state'] != 'open':
            return None
        if fresh['head']['sha'] == old:
            continue
        state, _ = check_state(full, fresh['head']['sha'], check_workflow)
        if state == 'none' and check_workflow:
            dispatch(full, check_workflow, fresh['head']['ref'])
        if state not in {'pending', 'none'}:
            return fresh
    return None


def dispatch(full, workflow, ref):
    if not DRY_RUN:
        subprocess.run(['gh', 'workflow', 'run', workflow, '--repo', full, '--ref', ref],
                       check=True, capture_output=True)


def merge(full, pr, log):
    if DRY_RUN:
        log.append(f'- #{pr["number"]} would merge: {pr["title"]}')
        return True
    gh(f'repos/{full}/pulls/{pr["number"]}/merge', 'PUT',
       {'merge_method': 'squash', 'sha': pr['head']['sha']})
    merged = gh(f'repos/{full}/pulls/{pr["number"]}').get('merged')
    log.append(f'- #{pr["number"]} {"merged" if merged else "merge did not land"}: {pr["title"]}')
    return bool(merged)


def is_candidate(pr):
    return (not pr.get('draft') and
            (pr['user']['type'] == 'Bot' or any(l['name'] == AI_LABEL for l in pr['labels'])))


def sweep_repo(full, cfg, red, log, budget_end):
    repo = gh(f'repos/{full}')
    default = repo['default_branch']
    check_workflow = repo_variable(full, 'PR_CHECK_WORKFLOW')
    pulls = gh(f'repos/{full}/pulls?state=open&per_page=100&sort=created&direction=asc')
    merged = []
    base_moved = False
    for pr in [p for p in pulls if is_candidate(p)]:
        pr = mergeable(full, pr['number'])
        if pr.get('mergeable') is False:
            ask_rebase(full, pr, log)
            continue
        if base_moved and DRY_RUN:
            log.append(f'- #{pr["number"]} would be rebased onto the merge above, then re-checked')
            continue
        if base_moved and time.time() < budget_end:
            # Its checks ran against a base that no longer exists; merge only what was
            # verified on top of what just landed.
            if not ask_rebase(full, pr, log):
                continue
            pr = wait_for_new_head(full, pr, check_workflow, min(budget_end, time.time() + REBASE_WAIT))
            if pr is None:
                log.append('  rebase or checks did not finish in time; next run picks it up')
                continue
        elif base_moved:
            log.append(f'- #{pr["number"]} left for the next run: time budget spent')
            continue
        state, failed = check_state(full, pr['head']['sha'], check_workflow)
        if state == 'none':
            if check_workflow:
                dispatch(full, check_workflow, pr['head']['ref'])
                log.append(f'- #{pr["number"]} had no checks; started {check_workflow}')
            else:
                log.append(f'- #{pr["number"]} has no checks and no PR_CHECK_WORKFLOW; never merged')
        elif state == 'pending':
            log.append(f'- #{pr["number"]} checks still running')
        elif state == 'blocked':
            log.append(f'- #{pr["number"]} BLOCKED: its check failed before running a step '
                       '(Actions budget or runner); no code fix can help')
        elif state == 'failure':
            attempts = repair_commits(full, pr['number'])
            if already_queued(full, pr['head']['sha'], 'pull-request'):
                log.append(f'- #{pr["number"]} red; this commit was already handed to the repair agent')
            elif attempts >= MAX_REPAIRS:
                log.append(f'- #{pr["number"]} NEEDS A HUMAN: still red after {attempts} repairs')
            elif repair_slot(full, red, log, f'#{pr["number"]}'):
                red.append({'repo': full, 'kind': 'pull_request', 'number': pr['number'],
                            'title': pr['title'], 'branch': pr['head']['ref'],
                            'sha': pr['head']['sha'], 'failed_runs': failed,
                            'check_workflow': check_workflow, 'repairs_so_far': attempts})
                mark_queued(full, pr['head']['sha'], 'pull-request')
                log.append(f'- #{pr["number"]} red; queued for repair (attempt {attempts + 1})')
        elif state == 'success':
            if merge(full, pr, log):
                merged.append(pr)
                base_moved = True
    if merged:
        if cfg.get('release'):
            cut_release(full, default, cfg['release'], merged, log)
        if cfg.get('rollout') and check_workflow:
            dispatch(full, check_workflow, default)
            log.append(f'- rolled out the batch: started {check_workflow} on {default}')
    # A scheduled check that calls the outside world, such as one exercising third-party
    # APIs, fails on main with no PR behind it; `watch` hands those to the repair agent too.
    for workflow in [check_workflow, *cfg.get('watch', [])]:
        check_default_branch(full, default, workflow, red, log)


def check_default_branch(full, default, check_workflow, red, log):
    if not check_workflow:
        return
    found = gh(f'repos/{full}/actions/workflows/{check_workflow}/runs?branch={default}&per_page=10',
               allow_404=True) or {}
    runs = [r for r in found.get('workflow_runs', []) if r['event'] != 'pull_request']
    # The newest run decides; a red run already superseded by one in flight is not work.
    if not runs or runs[0]['status'] != 'completed' or runs[0]['conclusion'] not in FAILED:
        return
    run = runs[0]
    if infrastructure_failure(full, run['id']):
        log.append(f'- {default} BLOCKED: {check_workflow} failed before running a step')
        return
    labelled = lambda p: any(l['name'] == AI_LABEL for l in p['labels'])
    if [p for p in gh(f'repos/{full}/pulls?state=open&per_page=100') if labelled(p)]:
        log.append(f'- {default} red; a repair PR is already open')
        return
    day_ago = time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(time.time() - 86400))
    recent = [p for p in gh(f'repos/{full}/pulls?state=closed&sort=updated&direction=desc&per_page=50')
              if labelled(p) and (p.get('merged_at') or '') > day_ago]
    if len(recent) >= MAX_REPAIRS or already_queued(full, run['head_sha'], check_workflow):
        log.append(f'- {default} NEEDS A HUMAN: red at {run["head_sha"][:7]} after '
                   f'{len(recent)} repair PRs in 24h')
        return
    if not repair_slot(full, red, log, default):
        return
    mark_queued(full, run['head_sha'], check_workflow)
    red.append({'repo': full, 'kind': 'default_branch', 'branch': default,
                'sha': run['head_sha'], 'failed_runs': [run['id']],
                'check_workflow': check_workflow})
    log.append(f'- {default} red at {run["head_sha"][:7]}; queued for repair')


def next_version(current):
    major, minor, patch = (int(p) for p in current.split('.'))
    return f'{major}.{minor}.{patch + 1}'


def prepend_changelog(path, version, reason):
    lines = path.read_text().splitlines(keepends=True)
    for i, line in enumerate(lines):
        if line.startswith('## ['):
            lines[i:i] = [f'## [{version}]\n', '\n', f'- {reason}\n', '\n']
            path.write_text(''.join(lines))
            return
    raise ValueError(f'{path.name} has no "## [" heading to prepend before')


def cut_release(full, default, release, merged, log):
    """One sweep, one patch release: dependency updates never change the public API."""
    reason = 'Dependency updates: ' + ', '.join(f'#{p["number"]}' for p in merged)
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp) / 'repo'
        token = os.environ['GH_TOKEN']

        def git(*args):
            subprocess.run(['git', '-C', str(work), *args], check=True, capture_output=True)

        subprocess.run(['git', 'clone', '--quiet', '--branch', default,
                        f'https://x-access-token:{token}@github.com/{full}.git', str(work)],
                       check=True, capture_output=True)
        git('config', 'user.name', BOT_NAME)
        git('config', 'user.email', BOT_EMAIL)
        changed = []
        if 'gradle' in release:
            gradle = work / release['gradle']
            text = gradle.read_text()
            current = re.search(r'versionName +"(\d+\.\d+\.\d+)"', text).group(1)
            code = int(re.search(r'versionCode +(\d+)', text).group(1))
            version = next_version(current)
            text = re.sub(r'(versionName +")\d+\.\d+\.\d+(")', rf'\g<1>{version}\g<2>', text)
            text = re.sub(r'(versionCode +)\d+', rf'\g<1>{code + 1}', text)
            gradle.write_text(text)
            changed.append(release['gradle'])
            tags = [f'v{version}']
        else:
            manifests = [work / m for m in release['manifests']]
            data = [json.loads(m.read_text()) for m in manifests]
            current = max((d['version'] for d in data),
                          key=lambda v: tuple(int(p) for p in v.split('.')))
            version = next_version(current)
            names = {d['name'] for d in data}
            for path, manifest in zip(manifests, data):
                manifest['version'] = version
                # Packages released together name each other at the version being released.
                for section in ('dependencies', 'devDependencies', 'peerDependencies'):
                    for name in names & set(manifest.get(section, {})):
                        manifest[section][name] = f'^{version}'
                path.write_text(json.dumps(manifest, indent=2) + '\n')
            changed += release['manifests']
            # Lockfile only, scripts off: resolves versions without running package code.
            subprocess.run(['npm', 'install', '--package-lock-only', '--ignore-scripts'],
                           cwd=work, capture_output=True)
            if (work / 'package-lock.json').exists():
                changed.append('package-lock.json')
            tags = ([f'v{version}'] if len(data) == 1 else
                    [f'{d["name"]}@{version}' for d in data])
        if release.get('changelog'):
            prepend_changelog(work / release['changelog'], version, reason)
            changed.append(release['changelog'])
        existing = subprocess.run(['git', '-C', str(work), 'tag', '-l', *tags],
                                  capture_output=True, text=True).stdout.split()
        if existing:
            log.append(f'- release NOT cut: tag {existing[0]} already exists')
            return
        if DRY_RUN:
            log.append(f'- would release {current} -> {version} as {" ".join(tags)}')
            return
        git('add', *changed)
        git('commit', '--quiet', '-m', f'chore: release v{version}')
        for tag in tags:
            # Annotated: `git push --follow-tags` silently skips a lightweight tag.
            git('tag', '-a', tag, '-m', tag)
        git('push', '--quiet', '--follow-tags', 'origin', f'HEAD:{default}')
        log.append(f'- released {current} -> {version} as {" ".join(tags)}')


def main():
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    config = json.loads((ROOT / '.github/dependency-merger.json').read_text())
    budget_end = time.time() + float(os.environ.get('MERGER_MINUTES', '100')) * 60
    red, summary, errors = [], [], 0
    for name, cfg in config['repos'].items():
        full = f'{config["owner"]}/{name}'
        log = []
        try:
            sweep_repo(full, cfg, red, log, budget_end)
        except Exception as error:  # one broken repository must not stop the others
            errors += 1
            log.append(f'- ERROR: {type(error).__name__}: {str(error)[:300]}')
        if log:
            summary.append(f'### {full}\n' + '\n'.join(log))
    (out / 'red.json').write_text(json.dumps(red, indent=2))
    heading = '## Dependency merger' + (' (dry run)' if DRY_RUN else '')
    body = '\n\n'.join(summary) or 'Nothing to merge.'
    (out / 'merger.md').write_text(f'{heading}\n\n{body}\n')
    print(f'{heading}\n\n{body}')
    return 1 if errors else 0


if __name__ == '__main__':
    raise SystemExit(main())
