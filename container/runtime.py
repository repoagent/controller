"""Container-owned configuration, skill installation and runtime preflight."""
import argparse
import json
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import urllib.error
import urllib.request
import urllib.parse
import quick_tunnel
import yaml

CONFIG = Path('/data/config/settings.json')
CODEX = Path('/data/credentials/codex')
# Operator-supplied Codex account credentials. The controller installs them into CODEX and applies a
# replacement made while it runs by restarting only its owned Codex app-server at idle.
CODEX_SUPPLY = Path('/data/credentials/codex-supply/auth.json')
SKILLS = Path('/data/config/skills')
REQUIRED_SKILLS = ('github-discussion', 'repoagent-orientation')  # Packaged beside the controller.
STATE = '/data/state/bridge.json'
CONTROLLER = ['/opt/repoagent/controller/repoagent']
INVENTORY = '/opt/repoagent/image-inventory.json'
# Externally injected controller credential: the unchanged enrollment document. Only the
# controller process receives it; it is never written, logged or passed as an argument.
ENROLLMENT_VARIABLE = 'REPOAGENT_ENROLLMENT'
# Nonsecret configuration supplied with it, one REPOAGENT_<OPTION> per configure option.
EXTERNAL_OPTIONS = ('repository', 'app-id', 'broker-url', 'clone', 'repository-settings', 'image-publishing', 'installation-id', 'repository-id',
                    'mention-user', 'model', 'web-search', 'connected-apps', 'allowed-app', 'mode', 'public-url', 'listen-port',
                    'reconcile-interval', 'dashboard-category')
FLAG_OPTIONS = ('clone', 'repository-settings', 'image-publishing')


def external_name(option):
    return 'REPOAGENT_' + option.upper().replace('-', '_')


def run(args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def settings():
    if not CONFIG.is_file():
        raise ValueError('Run ./repoagent setup first (or configure for noninteractive setup).')
    config = json.loads(CONFIG.read_text())
    policy_file = CONFIG.with_name('connected-apps.json')
    if policy_file.exists():
        policy = json.loads(policy_file.read_text())
        if not isinstance(policy, dict) or set(policy) != {'connectedApps', 'allowedApps'}:
            raise ValueError('Invalid connected-app policy file.')
        connected_apps(policy['connectedApps'], policy['allowedApps'])
        config.update(policy)
    return config


def save(value):
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    temporary = CONFIG.with_suffix('.tmp')
    policy = {key: value[key] for key in ('connectedApps', 'allowedApps') if key in value}
    runtime = {key: item for key, item in value.items() if key not in policy}
    temporary.write_text(json.dumps(runtime, indent=2) + '\n')
    temporary.chmod(0o600)
    temporary.replace(CONFIG)
    # Local account authority is independent of the immutable image/broker launch snapshot.
    if policy:
        mode, allowed = connected_apps(policy.get('connectedApps', 'disabled'), policy.get('allowedApps', []))
        policy_file = CONFIG.with_name('connected-apps.json')
        policy_temporary = policy_file.with_suffix('.tmp')
        policy_temporary.write_text(json.dumps({'connectedApps': mode, 'allowedApps': allowed}, indent=2) + '\n')
        policy_temporary.chmod(0o600)
        policy_temporary.replace(policy_file)


def status_port(config):
    # Keep status separate even when the operator selects 8081 for webhook ingress.
    return 8082 if config.get('listenPort', 8080) == 8081 else 8081


def connected_apps(mode, allowed):
    if mode not in ('disabled', 'selected', 'all'):
        raise ValueError('Connected apps must be disabled, selected or all.')
    if not isinstance(allowed, list) or any(not isinstance(app, str) or app == '_default' or not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_-]{0,199}', app) for app in allowed):
        raise ValueError('Allowed apps must be stable app IDs (letters, digits, underscores or hyphens; maximum 200 characters).')
    if (mode == 'selected') != bool(allowed):
        raise ValueError('Only selected connected-apps mode requires --allowed-app; other modes reject it.')
    return mode, sorted(set(allowed))


def selected_app_policy(args, config):
    mode = args.connected_apps if args.connected_apps is not None else config.get('connectedApps', 'disabled')
    allowed = args.allowed_app if args.allowed_app is not None else (config.get('allowedApps', []) if mode == 'selected' else [])
    return connected_apps(mode, allowed)


def bridge_args(config, *, check_auth=False, injected=False):
    mode, allowed = connected_apps(config.get('connectedApps', 'disabled'), config.get('allowedApps', []))
    args = ['--repo', config['repository'], '--app-id', config['appId'],
            '--workspace', '/workspace', '--state', STATE]
    args += ['--connected-apps', mode]
    for app in allowed:
        args += ['--allowed-app', app]
    if config.get('brokerUrl'):
        args += ['--broker-url', config['brokerUrl']]
        args += ['--enrollment-environment', ENROLLMENT_VARIABLE] if injected else ['--enrollment-file', '/data/enrollment/enrollment.json']
    else:
        args += ['--private-key', '/run/secrets/github-app.pem']
    if config.get('clone', False):
        args += ['--clone']
    if config.get('imagePublishing', False):
        args += ['--image-publishing']
    if config.get('repositorySettings', False):
        args += ['--repository-settings']
    if config.get('installationId'):
        args += ['--installation-id', str(config['installationId'])]
    if config.get('repositoryId') is not None:
        args += ['--repository-id', str(config['repositoryId'])]
    if config.get('mentionUser'):
        args += ['--mention-user', config['mentionUser']]
    listen_port = config.get('listenPort', 8080)
    if config.get('mode', 'polling') in ('fixed-url', 'quick-tunnel'):
        args += ['--listen-port', str(listen_port),
                 '--reconcile-interval', str(config.get('reconcileInterval', 300))]
        if config['mode'] == 'fixed-url':
            args += ['--webhook-url', config['publicUrl']]
    # The controller refuses a status port equal to its listener, so a listener configured on 8081 keeps starting.
    args += ['--status-port', str(status_port(config))]
    if config.get('dashboardCategory') and not check_auth:
        args += ['--dashboard-category', config['dashboardCategory'], '--image-inventory', INVENTORY]
    for url in config.get('enroll', []):
        args += ['--enroll', url]
    if CODEX_SUPPLY.is_file():
        args += ['--codex-auth', str(CODEX_SUPPLY)]
    return args


def supply_codex_auth(source):
    # Shares the credentials volume with a running agent: replace atomically so it never reads a partial file.
    content = Path(source).read_bytes()
    if not isinstance(json.loads(content), dict):
        raise ValueError('Codex credentials must be an auth.json object.')
    directory = CODEX_SUPPLY.parent
    if directory.is_symlink():
        raise ValueError('Codex credential supply cannot traverse links.')
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(dir=directory, prefix='.auth-')  # Created 0600.
    try:
        with os.fdopen(descriptor, 'wb') as file:
            file.write(content)
        os.replace(temporary, CODEX_SUPPLY)
    except BaseException:
        Path(temporary).unlink(missing_ok=True)
        raise


def select_tools():
    # Retained volumes may contain old startup updates; only image tools can identify a baseline release.
    paths = [p for p in os.environ['PATH'].split(os.pathsep) if p != '/data/tools/bin']
    os.environ['PATH'] = os.pathsep.join(paths)


def prepare_codex_home():
    # Named volumes can retain the image's older 0755 home. Tighten only our
    # genuine owned directory; never follow links or change credential contents.
    if any(parent.is_symlink() for parent in CODEX.parents):
        raise ValueError('Codex home cannot traverse links.')
    CODEX.mkdir(mode=0o700, parents=True, exist_ok=True)
    descriptor = os.open(CODEX, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        if os.fstat(descriptor).st_uid != os.getuid():
            raise ValueError('Codex home must be owned by the runtime user.')
        os.fchmod(descriptor, 0o700)
    finally:
        os.close(descriptor)


def configure(args, *, persist=True):
    config = settings() if CONFIG.exists() else {}
    mode, allowed = selected_app_policy(args, config)
    # Legacy saved choices no longer affect startup; rewritten settings omit the obsolete field.
    config.pop('toolUpdates', None)
    if not re.fullmatch(r'[\w.-]+/[\w.-]+', args.repository):
        raise ValueError('Repository must be OWNER/REPO.')
    if not re.fullmatch(r'(?:[0-9]+|Iv[A-Za-z0-9.]+)', args.app_id):
        raise ValueError('Supply the App ID or client ID, not a token.')
    broker_url = getattr(args, 'broker_url', None)
    enrollment_file = getattr(args, 'enrollment_file', None)
    broker = bool(broker_url or enrollment_file)
    if broker:
        if not broker_url or not enrollment_file or args.key_path:
            raise ValueError('Supply both --broker-url and --enrollment-file, without --key-path.')
        url = urllib.parse.urlsplit(broker_url)
        if url.scheme != 'https' or not url.hostname or url.username or url.password or url.path not in ('', '/') or url.query or url.fragment:
            raise ValueError('Broker URL must be a trusted HTTPS origin.')
    elif not args.key_path or not (Path(args.key_path).is_absolute() or PureWindowsPath(args.key_path).is_absolute()) or any(c in args.key_path for c in ',\n\r'):
        raise ValueError('Private-key path must be an absolute host path without commas/newlines.')
    if config and bool(config.get('brokerUrl')) != broker:
        raise ValueError('Changing credential mode requires a fresh instance.')
    if config.get('brokerUrl') and config['brokerUrl'] != broker_url:
        raise ValueError('Changing broker requires a fresh instance.')
    mention_user = args.mention_user
    if mention_user is None:
        mention_user = config.get('mentionUser', '') if config else 'repoagent'
    if mention_user and not re.fullmatch(r'[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*', mention_user):
        raise ValueError('Mention user must be a GitHub login without @.')
    if config and any(config.get(k) != v for k, v in [('repository', args.repository), ('appId', args.app_id)]):
        raise ValueError('Changing repository/App requires a new REPOAGENT_INSTANCE to preserve existing conversations.')
    if args.installation_id is not None and args.installation_id <= 0:
        raise ValueError('Expected installation ID must be positive.')
    if config.get('installationId') is not None and config['installationId'] != args.installation_id:
        raise ValueError('Changing expected installation identity requires a fresh instance and enrollment.')
    if not 1 <= args.listen_port <= 65535 or args.reconcile_interval < 1:
        raise ValueError('Listener port must be 1..65535 and reconciliation seconds must be positive.')
    if args.mode == 'fixed-url':
        url = urllib.parse.urlsplit(args.public_url)
        if url.scheme != 'https' or not url.hostname or url.username or url.password or url.path not in ('', '/') or url.query or url.fragment:
            raise ValueError('Fixed URL needs a public HTTPS origin without credentials, path, query or fragment.')
    image_publishing = getattr(args, 'image_publishing', False)
    if config and bool(config.get('imagePublishing', False)) != image_publishing:
        raise ValueError('Changing image-publishing authority requires a fresh instance and enrollment.')
    repository_settings = getattr(args, 'repository_settings', False)
    # Broker reads need an explicit repository-settings profile (runtime v3), so the choice is
    # fixed for the instance like clone. Direct-App instances only change their own token request.
    if config and broker and bool(config.get('repositorySettings', False)) != repository_settings:
        raise ValueError('Changing repository-settings authority requires a fresh instance and enrollment.')
    clone = getattr(args, 'clone', False)
    if config and bool(config.get('clone', False)) != clone:
        raise ValueError('Changing clone authority requires a fresh instance and enrollment.')
    repository_id = getattr(args, 'repository_id', None)
    if repository_id is None:
        repository_id = config.get('repositoryId')
    if repository_id is not None:
        if repository_id <= 0 or not broker or not (clone or image_publishing):
            raise ValueError('Expected repository ID requires broker clone or image-publishing mode and a positive ID.')
        if config.get('repositoryId') is not None and config['repositoryId'] != repository_id:
            raise ValueError('Changing expected repository identity requires a fresh instance and enrollment.')
        config['repositoryId'] = repository_id
    dashboard = getattr(args, 'dashboard_category', None)
    if dashboard is not None:
        if dashboard and (not dashboard.strip() or len(dashboard) > 100 or any(not c.isprintable() for c in dashboard)):
            raise ValueError('Dashboard category must be an existing Discussion category name of at most 100 printable characters.')
        # Only a configured dashboard carries this key, so other configurations keep their exact field set.
        if dashboard:
            config['dashboardCategory'] = dashboard
        else:
            config.pop('dashboardCategory', None)
    # Only configurations that read settings carry this key, so others keep their exact field set.
    if repository_settings:
        config['repositorySettings'] = True
    else:
        config.pop('repositorySettings', None)
    if image_publishing:
        config['imagePublishing'] = True
    config.update(connectedApps=mode, allowedApps=allowed)
    config.update(clone=clone, repository=args.repository, appId=args.app_id, keyPath=args.key_path,
                  brokerUrl=broker_url,
                  installationId=args.installation_id, mentionUser=mention_user, model=args.model, webSearch=args.web_search,
                  mode=args.mode, publicUrl=args.public_url,
                  listenPort=args.listen_port, reconcileInterval=args.reconcile_interval)
    prepare_codex_home()
    if persist:
        save(config)
    # The container is the operator-selected execution boundary. The bridge has no approval UI.
    (CODEX / 'config.toml').write_text('model = ' + json.dumps(args.model) + '\nweb_search = ' + json.dumps(args.web_search) + '\napproval_policy = "never"\nsandbox_mode = "danger-full-access"\ncli_auth_credentials_store = "file"\n')
    print(f'Connected apps: {mode}; allowed app IDs: {allowed}. Changes apply on restart.', flush=True)
    print(f"{'Configured' if persist else 'External configuration (not saved):'} {args.repository}; App {args.app_id}; model {args.model}.", flush=True)
    return config


def runtime_settings(injected):
    """Saved configuration, or external configuration supplied with an injected enrollment."""
    supplied = {option: os.environ[external_name(option)] for option in EXTERNAL_OPTIONS if external_name(option) in os.environ}
    if not supplied and injected is None:
        return settings()
    if injected is None:
        raise ValueError(f'External configuration requires the {ENROLLMENT_VARIABLE} controller credential. '
                         'No enrollment volume copy or personal gh sign-in substitutes for it.')
    required = [external_name(option) for option in ('repository', 'app-id', 'broker-url') if not supplied.get(option)]
    if required:
        raise ValueError(f'{ENROLLMENT_VARIABLE} requires external configuration: supply ' + ', '.join(required) + '.')
    if CONFIG.exists() or CONFIG.is_symlink():
        raise ValueError('This instance has saved configuration. Use either saved configuration or external '
                         f'{ENROLLMENT_VARIABLE} configuration, not both; choose a fresh instance to switch.')
    arguments = []
    for option, value in supplied.items():
        if option in FLAG_OPTIONS:
            if value not in ('true', 'false'):
                raise ValueError(external_name(option) + ' must be true or false.')
            arguments += ['--' + option] if value == 'true' else []
        elif option == 'allowed-app':
            arguments.extend('--allowed-app=' + app for app in value.split(','))
        elif value or option in ('mention-user', 'public-url'):
            arguments.append(f'--{option}={value}')
    try:
        args = configure_arguments(argparse.ArgumentParser(allow_abbrev=False, add_help=False, exit_on_error=False)).parse_args(arguments)
    except argparse.ArgumentError as error:
        raise ValueError('Invalid external configuration: ' + str(error)) from None
    args.enrollment_file = ENROLLMENT_VARIABLE  # Selects broker mode; the controller reads the variable itself.
    return configure(args, persist=False)


def import_enrollment():
    """Transport only: the controller owns all credential policy."""
    directory = Path('/data/enrollment')
    info = directory.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != 1000 or stat.S_IMODE(info.st_mode) != 0o700:
        raise ValueError('Enrollment volume must be a private UID1000 directory.')
    target = directory / 'enrollment.json'
    def check_target():
        try:
            existing = target.lstat()
        except FileNotFoundError:
            return
        if not stat.S_ISREG(existing.st_mode) or existing.st_uid != 1000 or stat.S_IMODE(existing.st_mode) != 0o600 or existing.st_nlink != 1:
            raise ValueError('Unsafe existing enrollment target; refusing import.')
    check_target()
    data = sys.stdin.buffer.read(65537)
    if not data or len(data) > 65536:
        raise ValueError('Enrollment input must contain 1..65536 bytes.')
    descriptor, temporary = tempfile.mkstemp(prefix='.enrollment-', dir=directory)
    try:
        with os.fdopen(descriptor, 'wb') as output:
            output.write(data)
            output.flush()
            os.fsync(output.fileno())
        check_target()
        os.replace(temporary, target)
        descriptor = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            os.fsync(descriptor)
        finally:
            os.close(descriptor)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


class SafeRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        redirected = super().redirect_request(req, fp, code, msg, headers, newurl)
        if redirected is not None:
            redirected.remove_header('Authorization')
        return redirected


def install_skills(selection_path, token_path=None):
    selection = json.loads(Path(selection_path).read_text())
    if not isinstance(selection, list):
        raise ValueError('Skills configuration must be a JSON array.')
    resolved = []
    with tempfile.TemporaryDirectory(dir=SKILLS.parent) as directory:
        staging = Path(directory) / 'skills'
        staging.mkdir()
        for index, item in enumerate(selection):
            if not isinstance(item, dict) or not all(isinstance(item.get(key), str) for key in ('repository', 'revision', 'path')):
                raise ValueError('Each selected skill needs string repository, revision and path fields.')
            repo, revision, location = item['repository'], item['revision'], item['path']
            if not re.fullmatch(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+', repo) or not re.fullmatch(r'[0-9a-f]{40}', revision):
                raise ValueError('Each skill needs OWNER/REPO and a full immutable 40-character commit SHA.')
            parts = PurePosixPath(location)
            if parts.is_absolute() or '..' in parts.parts or '\\' in location:
                raise ValueError('Skill path must stay within its source repository.')
            request = urllib.request.Request(f'https://api.github.com/repos/{repo}/tarball/{revision}', headers={'User-Agent': 'repoagent-skill-setup'})
            if item.get('private'):
                if not token_path:
                    raise ValueError('Private skills require an explicitly supplied --skill-token-file with source access.')
                request.add_header('Authorization', 'Bearer ' + Path(token_path).read_text().strip())
            archive = Path(directory) / f'{index}.tar.gz'
            try:
                with urllib.request.build_opener(SafeRedirect()).open(request, timeout=60) as response, archive.open('wb') as target:
                    shutil.copyfileobj(response, target)
            except urllib.error.HTTPError as error:
                raise ValueError(f'Skill source {repo}@{revision} unavailable (HTTP {error.code}); check revision, authorization and source repository permissions.') from None
            extracted = Path(directory) / str(index)
            with tarfile.open(archive) as tar:
                tar.extractall(extracted, filter='data')
            roots = list(extracted.iterdir())
            source = (roots[0] / location).resolve()
            if not source.is_relative_to(extracted.resolve()) or not (source / 'SKILL.md').is_file():
                raise ValueError(f'Missing skill at {repo}:{location}.')
            text = (source / 'SKILL.md').read_text()
            header = re.match(r'\A---\n(.*?)\n---(?:\n|\Z)', text, re.DOTALL)
            try:
                metadata = yaml.safe_load(header.group(1)) if header else None
            except yaml.YAMLError:
                metadata = None
            if not isinstance(metadata, dict) or not isinstance(metadata.get('name'), str) or not isinstance(metadata.get('description'), str) or not metadata['description'].strip():
                raise ValueError(f'Invalid skill metadata at {repo}:{location}.')
            name = metadata['name']
            if not re.fullmatch(r'[a-z0-9][a-z0-9-]{0,63}', name):
                raise ValueError(f'Invalid skill name at {repo}:{location}.')
            if name in REQUIRED_SKILLS or (staging / name).exists():
                raise ValueError(f'Duplicate or reserved skill name: {name}.')
            if any(p.is_symlink() for p in source.rglob('*')):
                raise ValueError(f'Skill {name} contains symlinks; use regular files.')
            shutil.copytree(source, staging / name)
            resolved.append(dict(name=name, repository=repo, revision=revision, path=location))
        SKILLS.mkdir(exist_ok=True)
        # The operator must keep setup/start commands sequential; the host CLI rejects a running agent.
        for old in SKILLS.iterdir():
            if old.is_dir(): shutil.rmtree(old)
            else: old.unlink()
        for skill in staging.iterdir(): shutil.move(str(skill), SKILLS / skill.name)
    (CONFIG.parent / 'skills.json').write_text(json.dumps(resolved, indent=2) + '\n')
    print(json.dumps({'required': list(REQUIRED_SKILLS), 'selected': resolved}, indent=2))


def configure_arguments(configure_parser):
    configure_parser.add_argument('--repository', required=True)
    configure_parser.add_argument('--app-id', required=True)
    configure_parser.add_argument('--key-path')
    configure_parser.add_argument('--broker-url')
    configure_parser.add_argument('--enrollment-file')
    configure_parser.add_argument('--clone', action='store_true')
    configure_parser.add_argument('--repository-settings', action='store_true')
    configure_parser.add_argument('--image-publishing', action='store_true')
    configure_parser.add_argument('--installation-id', type=int)
    configure_parser.add_argument('--repository-id', type=int)
    configure_parser.add_argument('--mention-user')
    configure_parser.add_argument('--model', default='gpt-6.1-sol')
    configure_parser.add_argument('--connected-apps', choices=['disabled', 'selected', 'all'])
    configure_parser.add_argument('--allowed-app', action='append')
    configure_parser.add_argument('--web-search', choices=['live', 'cached', 'disabled'], default='live')
    configure_parser.add_argument('--mode', choices=['polling', 'fixed-url', 'quick-tunnel'], default='polling')
    configure_parser.add_argument('--public-url', default='')
    configure_parser.add_argument('--listen-port', type=int, default=8080)
    configure_parser.add_argument('--reconcile-interval', type=int, default=300)
    configure_parser.add_argument('--dashboard-category')
    return configure_parser


def main():
    os.umask(0o077)
    # Sign-in checks and tunnels never inherit an injected controller credential.
    injected = os.environ.pop(ENROLLMENT_VARIABLE, None)
    # Local commands exec only the matching CLI against this running container's fixed state path.
    # They do not read account settings, sign in, take controller ownership or start a provider runtime.
    if len(sys.argv) > 1 and sys.argv[1] in ('activity', 'remote'):
        arguments = sys.argv[2:]
        if any(value == '--state' or value.startswith('--state=') for value in arguments):
            raise ValueError('Container local commands use the selected instance state; --state cannot be overridden.')
        selected = [] if (sys.argv[1] == 'remote' and not arguments) or any(value in ('--help', '-h') for value in arguments) else ['--state', STATE]
        os.execv(CONTROLLER[0], CONTROLLER + [sys.argv[1], *arguments, *selected])
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest='command', required=True)
    configure_arguments(sub.add_parser('configure', allow_abbrev=False))
    validation = sub.add_parser('validate-connected-apps', allow_abbrev=False)
    validation.add_argument('--connected-apps', choices=['disabled', 'selected', 'all'])
    validation.add_argument('--allowed-app', action='append')
    get = sub.add_parser('get'); get.add_argument('key')
    login = sub.add_parser('login')
    login.add_argument('--non-interactive', action='store_true')
    for name in ['import-enrollment', 'apps', 'versions', 'check', 'start', 'participant-login', 'participant-identity', 'state', 'skills', 'status', 'logs', 'supply-codex-auth']:
        sub.add_parser(name)
    skills = sub.add_parser('install-skills'); skills.add_argument('selection'); skills.add_argument('--token-file')
    enroll = sub.add_parser('enroll'); enroll.add_argument('urls', nargs='+')
    args = parser.parse_args()
    select_tools()
    if args.command == 'import-enrollment': import_enrollment()
    elif args.command == 'configure': configure(args)
    elif args.command == 'validate-connected-apps':
        mode, allowed = selected_app_policy(args, settings() if CONFIG.exists() else {})
        print(json.dumps({'connectedApps': mode, 'allowedApps': allowed}))
    elif args.command == 'get':
        value = settings().get(args.key)
        print('\n'.join(value) if isinstance(value, list) else value or '')
    elif args.command == 'apps':
        prepare_codex_home()
        supply = ['--codex-auth', str(CODEX_SUPPLY)] if CODEX_SUPPLY.is_file() else []
        run(CONTROLLER + ['apps', '--workspace', '/workspace'] + supply)
    elif args.command == 'versions':
        print('RepoAgent container; uid=' + str(os.getuid()), flush=True)
        version = subprocess.check_output(CONTROLLER + ['--version'], text=True).strip()
        print('repoagent version: ' + version, flush=True)
        run([sys.executable, '--version'])
        for name in ['gh', 'codex', 'rg', 'cloudflared']:
            if shutil.which(name): run([name, '--version'])
    elif args.command == 'install-skills': install_skills(args.selection, args.token_file)
    elif args.command == 'supply-codex-auth': supply_codex_auth('/run/secrets/codex-auth.json')
    elif args.command == 'skills': print((CONFIG.parent / 'skills.json').read_text() if (CONFIG.parent / 'skills.json').exists() else '[]')
    elif args.command == 'login':
        if subprocess.run(['codex', 'login', 'status']).returncode:
            if args.non_interactive:
                raise ValueError('No valid container Codex sign-in. Supply --codex-auth to the installer or rerun interactively to sign in.')
            result = subprocess.run(['codex', 'login', '--device-auth'])
            if result.returncode:
                raise ValueError('Enable device-code login in ChatGPT security/workspace settings, then rerun login. Alternatively use ./repoagent import-codex-auth /explicit/path/auth.json. No host sign-in is changed.')
    elif args.command == 'participant-login':
        os.environ['GH_CONFIG_DIR'] = '/data/participant'
        run(['gh', 'auth', 'login', '--hostname', 'github.com', '--git-protocol', 'https', '--web', '--skip-ssh-key'])
    elif args.command == 'participant-identity':
        os.environ['GH_CONFIG_DIR'] = '/data/participant'; run(['gh', 'api', 'user', '--jq', '.login'])
    elif args.command == 'enroll':
        config = settings()
        for url in args.urls:
            if not re.fullmatch('https://github.com/' + re.escape(config['repository']) + r'/discussions/\d+', url):
                raise ValueError('Enrollment URL must belong to the configured repository.')
        config['enroll'] = list(dict.fromkeys(config.get('enroll', []) + args.urls)); save(config)
    elif args.command == 'state': print(Path(STATE).read_text())
    elif args.command in ('status', 'logs'):
        # Operator status and retained logs come from the controller; neither takes its lease.
        os.execv(CONTROLLER[0], CONTROLLER + [args.command, '--state', STATE])
    elif args.command in ('check', 'start'):
        if args.command == 'start' and Path('/data/enrollment/reauthorization.json').exists():
            raise ValueError('Reauthorization is pending; resume Action Reauthorize before starting.')
        config = runtime_settings(injected)
        external = injected is not None
        # Only the controller receives the injected credential; it removes it before starting children.
        controller = os.environ | ({ENROLLMENT_VARIABLE: injected} if external else {})
        if not CODEX_SUPPLY.is_file():  # Otherwise the controller validates and installs the supply before agent runtime use.
            run(['codex', 'login', 'status'])
        if args.command == 'check':
            # Check the webhook grant without creating a tunnel or registering a hook.
            endpoint = ['--webhook-url', 'https://quick-tunnel.invalid'] if config.get('mode') == 'quick-tunnel' else []
            run(CONTROLLER + bridge_args(config, check_auth=True, injected=external) + endpoint + ['--check-auth'], env=controller)
        elif config.get('mode') == 'quick-tunnel':
            sys.exit(quick_tunnel.run(CONTROLLER + bridge_args(config, injected=external), config.get('listenPort', 8080), controller,
                                      status_port=status_port(config)))
        else:
            os.execve(CONTROLLER[0], CONTROLLER + bridge_args(config, injected=external), controller)


if __name__ == '__main__':
    try: main()
    except (ValueError, KeyError, OSError, subprocess.SubprocessError) as error:
        print('RepoAgent setup/runtime failed: ' + str(error), file=sys.stderr)
        sys.exit(1)
