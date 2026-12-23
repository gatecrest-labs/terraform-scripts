#!/usr/bin/env python3
"""Runs an app's image locally the way the cluster runs it, then restarts it.

Checks that the image's user matches, the app starts, a user can sign in after a restart, and
nothing is written outside the data disk. Needs Docker and Terraform. No cloud account.

usage: scripts/smoke.py <app> [git ref]
"""

import http.cookiejar
import json
import pathlib
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
PASSWORD = "Smoke-Test-Passw0rd!"
# Writes that are fine to lose: caches, temporary files, Python bytecode and gunicorn's control socket.
THROWAWAY = re.compile(r"^/(tmp|dev|proc|sys|var/tmp|root|home/[^/]+/\.(cache|gunicorn))(/|$)|__pycache__|\.pyc$")

# How to run Terraform for each app (values are placeholders), and how to add a user.
APPS = {
    "chkhealth": {
        "vars": ["mds_primary=mds.example.invalid"],
        "add_user": [".venv/bin/python", "manage_users.py", "add", "smoke", "--password", PASSWORD, "--role", "admin"],
    },
    "4thealth-plus": {
        "vars": ["fmg_host=fmg.example.invalid"],
        # A change made from the Admin page, checked again after the restart.
        "change": ["python", "-c", "from app import naming_standards as n; from app.planner import standards as s; d = s.load_naming(); d['smoke_marker'] = 'kept'; n.atomic_write_text(n._NAMING_PATH, n.yaml.safe_dump(d))"],
        "changed": ["python", "-c", "from app.planner import standards as s; assert s.load_naming()['smoke_marker'] == 'kept'"],
        "add_user": ["python", "manage_users.py", "add", "smoke", "--password", PASSWORD, "--role", "admin"],
    },
    "4thealth": {
        "vars": ["fmg_host=fmg.example.invalid"],
        "add_user": ["python", "manage_users.py", "add", "smoke", "--password", PASSWORD, "--role", "admin"],
    },
    "4tlog": {
        "vars": [],
        "add_user": ["python", "manage_users.py", "add", "smoke", "--password", PASSWORD, "--role", "admin"],
    },
    "4tlog:demo": {"vars": ["demo_mode=true"], "sign_in": ("demo-admin", "gatecrest-demo")},
    # This app asks for the password twice instead of taking it as an option.
    "f5health": {
        "vars": ["devices_file=tests/devices.json"],
        "add_user": ["python", "manage_users.py", "add", "smoke", "--role", "admin"],
        "input": f"{PASSWORD}\n{PASSWORD}\n",
    },
    "f5health:demo": {
        "vars": ["demo_mode=true"],
        "add_user": ["python", "manage_users.py", "add", "smoke", "--role", "admin"],
        "input": f"{PASSWORD}\n{PASSWORD}\n",
    },
    "4texecutive": {"vars": [], "add_user": ["python", "manage_users.py", "create", "smoke", PASSWORD]},
    "4tanalyst": {
        "vars": [],
        "add_user": [
            "python", "-c",
            "import pty,sys,os,time\n"
            "pid,fd=pty.fork()\n"
            "if pid==0: os.execvp('python',['python','-m','fwanalyst_server.admin_cli','create-user','smoke','--role','admin'])\n"
            "for _ in range(2):\n"
            "    time.sleep(3); os.write(fd,(sys.argv[1]+'\\n').encode())\n"
            "time.sleep(3); print(os.read(fd,4096).decode())\n"
            "sys.exit(os.waitpid(pid,0)[1]>>8)",
            PASSWORD,
        ],
        "login_path": "/admin/login",
        "secrets": {
            "/run/secrets-in/credentials.yaml":
                "server:\n  auth_token: smoke-token\nweb_admin:\n  secret_key: smoke-secret-key-0123456789abcdef0123\n",
        },
        # Requests without the token must be refused.
        "refused": "/mcp",
    },
    # Demo mode has its own sign-in, so no user is added.
    "4thealth-plus:demo": {"vars": ["demo_mode=true"], "sign_in": ("demo-admin", "gatecrest-demo")},
}


def run(*args, check=True, **kwargs):
    result = subprocess.run(args, capture_output=True, text=True, **kwargs)
    if check and result.returncode:
        sys.exit(f"command failed: {' '.join(args)}\n{result.stdout}{result.stderr}")
    return result


def app_spec(app):
    variables = ["project_id=example-project", "image=example.invalid/app:1", "hostname=app.example.internal"]
    variables += APPS[app]["vars"]
    folder = ROOT / app.split(":")[0] / "gcp"
    run("terraform", f"-chdir={folder}", "init", "-backend=false", "-input=false")
    with tempfile.TemporaryDirectory() as empty:
        args = ["terraform", f"-chdir={folder}", "console", f"-state={empty}/none.tfstate"]
        args += [f"-var={v}" for v in variables]
        out = run(*args, input="jsonencode(local.app_spec)\n").stdout
    return json.loads(json.loads(out.strip()))


def build(app, ref, work):
    repo = dict(
        line.split("=", 1)
        for line in (ROOT / "scripts/apps.env").read_text().splitlines()
        if line and not line.startswith("#")
    )[app.split(":")[0]]
    src = work / "src"
    run("git", "init", "-q", str(src))
    run("git", "-C", str(src), "fetch", "-q", "--depth", "1", repo, ref)
    run("git", "-C", str(src), "checkout", "-q", "FETCH_HEAD")
    tag = f"smoke-{app.split(':')[0]}:latest"
    dockerfile = ROOT / app.split(":")[0] / "Dockerfile"
    extra = ["-f", str(dockerfile)] if dockerfile.exists() else []
    run("docker", "build", "-q", "--platform", "linux/amd64", "-t", tag, *extra, str(src))
    return tag


class Pod:
    def __init__(self, app, spec, image, work):
        self.secrets = APPS[app].get("secrets", {})
        self.app, self.spec, self.image, self.work = app, spec, image, work
        label = app.replace(":", "-")
        self.volume = f"smoke-{label}-data"
        self.names = [f"smoke-{label}"] + [f"smoke-{label}-{n}" for n in spec.get("extra_containers", {})]

    def hardening(self):
        uid = str(self.spec["run_as_uid"])
        return ["--platform", "linux/amd64", "--user", f"{uid}:{uid}", "--cap-drop", "ALL",
                "--security-opt", "no-new-privileges"]

    def prepare(self):
        run("docker", "volume", "create", self.volume)
        uid = self.spec["run_as_uid"]
        # The cluster hands the disk to the app's group (fsGroup); do the same here.
        run("docker", "run", "--rm", "--platform", "linux/amd64", "--user", "0", "--entrypoint", "sh",
            "-v", f"{self.volume}:/vol", self.image, "-c", f"chown {uid}:{uid} /vol && chmod 2775 /vol")
        files = self.spec.get("file_mounts", {})
        if files:
            seed = self.work / "seed"
            seed.mkdir(exist_ok=True)
            for path, content in files.items():
                (seed / pathlib.Path(path).name).write_text(content)
            run("docker", "run", "--rm", *self.hardening(), "--entrypoint", "sh",
                "-v", f"{self.volume}:/vol", "-v", f"{seed}:/seed:ro",
                "-v", f"{ROOT / 'modules/app/seed.sh'}:/seed.sh:ro", self.image,
                "/seed.sh", "/seed", "/vol/.files")

    def mounts(self):
        data = self.spec["data_mount_path"]
        args = ["--mount", f"type=volume,src={self.volume},dst={data}"]
        for path in self.spec.get("file_mounts", {}):
            args += ["--mount", f"type=volume,src={self.volume},dst={path},volume-subpath=.files/{pathlib.Path(path).name}"]
        settings = self.work / "settings"
        settings.mkdir(exist_ok=True)
        for path, content in self.spec.get("config_files", {}).items():
            local = settings / pathlib.Path(path).name
            local.write_text(content)
            args += ["-v", f"{local}:{path}:ro"]
        for path, content in self.secrets.items():
            local = settings / pathlib.Path(path).name
            local.write_text(content)
            local.chmod(0o644)
            args += ["-v", f"{local}:{path}:ro"]
        return args

    def linked(self, command):
        links = [f"file:{p}" for p in self.spec.get("linked_files", [])]
        links += [f"dir:{p}" for p in self.spec.get("linked_dirs", [])]
        if not links:
            return command
        script = (ROOT / "modules/app/link.sh").read_text()
        return ["sh", "-c", script, "link", self.spec["data_mount_path"], *links, "--", *command]

    def start(self):
        base = dict(self.spec["env"], SECRET_KEY="smoke-test-secret-key-0123456789abcdef")
        processes = [(self.spec.get("command", []), {})]
        processes += [(c["command"], c.get("env", {})) for c in self.spec.get("extra_containers", {}).values()]
        for index, (name, (command, own_env)) in enumerate(zip(self.names, processes)):
            env_args = [arg for k, v in {**base, **own_env}.items() for arg in ("-e", f"{k}={v}")]
            network = ["-p", f"127.0.0.1:18099:{self.spec['port']}"] if index == 0 else ["--network", f"container:{self.names[0]}"]
            command = self.linked(command) if command else []
            entry = ["--entrypoint", command[0]] if command else []
            run("docker", "run", "-d", "--name", name, *self.hardening(), *network, *env_args,
                *self.mounts(), *entry, self.image, *command[1:])

    def stop(self):
        for name in reversed(self.names):
            run("docker", "rm", "-f", name, check=False)

    def wait_until_up(self):
        url = f"http://127.0.0.1:18099{self.spec['health_path']}"
        for _ in range(60):
            try:
                with urllib.request.urlopen(url, timeout=3) as response:
                    if response.status == 200:
                        return
            except OSError:
                time.sleep(2)
        sys.exit(f"the app never answered on {url}\n{run('docker', 'logs', self.names[0], check=False).stderr[-3000:]}")

    def stray_writes(self):
        mounted = [self.spec["data_mount_path"], *self.spec.get("file_mounts", {}), *self.spec.get("config_files", {}), *self.secrets]
        # Links made at start are meant to be there; what they point at is on the disk.
        mounted += self.spec.get("linked_files", []) + self.spec.get("linked_dirs", [])
        stray = set()
        for name in self.names:
            for line in run("docker", "diff", name).stdout.splitlines():
                kind, path = line.split(" ", 1)
                if THROWAWAY.search(path) or any(path == m or path.startswith(m + "/") for m in mounted):
                    continue
                # A changed folder is only the parent of something listed separately.
                if kind == "C" or any(m.startswith(path + "/") for m in mounted):
                    if run("docker", "exec", name, "test", "-d", path, check=False).returncode == 0:
                        continue
                stray.add(path)
        return sorted(stray)


def sign_in(username="smoke", password=PASSWORD, path="/login"):
    base = f"http://127.0.0.1:18099{path}"
    # The app marks its cookie Secure; send it over this local plain-HTTP connection anyway.
    jar = http.cookiejar.CookieJar(http.cookiejar.DefaultCookiePolicy(secure_protocols=("http", "https")))
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
    page = opener.open(base, timeout=10).read().decode()
    token = re.search(r'name="csrf_token"[^>]*value="([^"]+)"', page)
    form = {"username": username, "password": password}
    if token:
        form["csrf_token"] = token.group(1)
    try:
        response = opener.open(base, data=urllib.parse.urlencode(form).encode(), timeout=10)
    except urllib.error.HTTPError:
        return False  # wrong user or password
    return "/login" not in response.url


def is_refused(path):
    try:
        urllib.request.urlopen(f"http://127.0.0.1:18099{path}", timeout=10)
    except urllib.error.HTTPError as error:
        return error.code == 401
    return False


def main():
    if len(sys.argv) not in (2, 3) or sys.argv[1] not in APPS:
        sys.exit(f"usage: {sys.argv[0]} <{'|'.join(APPS)}> [git ref]")
    app, ref = sys.argv[1], sys.argv[2] if len(sys.argv) == 3 else "main"
    failures = []
    with tempfile.TemporaryDirectory() as folder:
        work = pathlib.Path(folder)
        spec = app_spec(app)
        image = build(app, ref, work)
        uid = int(run("docker", "run", "--rm", "--platform", "linux/amd64", "--entrypoint", "id", image, "-u").stdout)
        if uid != spec["run_as_uid"]:
            sys.exit(f"the image runs as user {uid}, but the Terraform says {spec['run_as_uid']}")
        pod = Pod(app, spec, image, work)
        pod.stop()
        run("docker", "volume", "rm", "-f", pod.volume, check=False)
        try:
            pod.prepare()
            pod.start()
            pod.wait_until_up()
            if "add_user" in APPS[app]:
                run("docker", "exec", "-i", pod.names[0], *APPS[app]["add_user"], input=APPS[app].get("input", ""))
            account = APPS[app].get("sign_in", ("smoke", PASSWORD))
            if not sign_in(*account, path=APPS[app].get("login_path", "/login")):
                failures.append("sign-in failed before the restart")
            if "refused" in APPS[app] and not is_refused(APPS[app]["refused"]):
                failures.append(f"{APPS[app]['refused']} answered without a token")
            if "change" in APPS[app]:
                run("docker", "exec", "-e", "SECRET_KEY=smoke-test-secret-key-0123456789abcdef", pod.names[0], *APPS[app]["change"])
            time.sleep(20)  # give background jobs a chance to write
            failures += [f"written outside the data disk: {p}" for p in pod.stray_writes()]
            pod.stop()
            pod.prepare()
            pod.start()
            pod.wait_until_up()
            if not sign_in(*account, path=APPS[app].get("login_path", "/login")):
                failures.append("the user was lost in the restart")
            if "changed" in APPS[app] and run("docker", "exec", "-e", "SECRET_KEY=smoke-test-secret-key-0123456789abcdef", pod.names[0], *APPS[app]["changed"], check=False).returncode:
                failures.append("the change made before the restart was lost")
            for name in pod.names:
                state = run("docker", "inspect", "-f", "{{.State.Running}}", name).stdout.strip()
                if state != "true":
                    failures.append(f"{name} stopped: {run('docker', 'logs', name, check=False).stderr[-1500:]}")
        finally:
            pod.stop()
            run("docker", "volume", "rm", "-f", pod.volume, check=False)
            run("docker", "rmi", "-f", image, check=False)
    for failure in failures:
        print(f"FAIL {failure}")
    print(f"{app}: {'FAILED' if failures else 'passed'}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
