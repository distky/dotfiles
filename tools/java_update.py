#!/usr/bin/env python3
"""Check and update what the Java container image pins.

    python3 tools/java_update.py                  what is pinned and what is newest
    python3 tools/java_update.py update           update everything that is behind
    python3 tools/java_update.py update jdtls     update only these pieces
    python3 tools/java_update.py update --jdk 29  move to another JDK
    python3 tools/java_update.py verify           test the versions pinned now

`update` builds the new image and tests it with a real Spring Boot project before
it changes the Containerfile. It never commits and never touches $HOME.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
NVIM = REPO / "dot_config/nvim"
CONTAINERFILE = NVIM / "container/Containerfile"
SPRING_LUA = NVIM / "lua/distky/languages/java/spring.lua"

REGISTRY = "https://registry.access.redhat.com/v2/hi/openjdk/manifests/"
JDTLS = "https://download.eclipse.org/jdtls/milestones/"
MAVEN = "https://repo1.maven.org/maven2/"
OPEN_VSX = "https://open-vsx.org/api/VMware/vscode-spring-boot"

# piece -> its URL in the Containerfile; the group is the version
URLS = {
    "jdtls": r"https://download\.eclipse\.org/jdtls/milestones/[\d.]+/jdt-language-server-([\d.]+-\d+)\.tar\.gz",
    "lombok": r"https://repo1\.maven\.org/maven2/org/projectlombok/lombok/[^/]+/lombok-([\d.]+)\.jar",
    "java-debug": r"https://repo1\.maven\.org/maven2/com/microsoft/java/com\.microsoft\.java\.debug\.plugin/[^/]+"
    r"/com\.microsoft\.java\.debug\.plugin-([\d.]+)\.jar",
    "spring": r"https://open-vsx\.org/api/VMware/vscode-spring-boot/[^/]+/file/VMware\.vscode-spring-boot-([\d.]+)\.vsix",
}
PIECES = ["jdk", *URLS]
CHANGES = {
    "jdk": "https://images.redhat.com",
    "jdtls": "https://github.com/eclipse-jdtls/eclipse.jdt.ls/blob/main/CHANGELOG.md",
    "lombok": "https://projectlombok.org/changelog",
    "java-debug": "https://github.com/microsoft/java-debug/releases",
    "spring": "https://github.com/spring-projects/spring-tools/releases",
}


class Problem(Exception):
    """Something to tell the user, without a traceback."""


def fetch(url):
    try:
        with urllib.request.urlopen(url, timeout=60) as response:
            return response.read()
    except OSError as error:
        raise Problem(f"cannot read {url}: {error}") from error


def text(url):
    return fetch(url).decode()


def image_digest(tag):
    """The digest of a base image tag for all architectures, or None without such a tag."""
    accept = "application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json"
    request = urllib.request.Request(REGISTRY + tag, method="HEAD", headers={"Accept": accept})
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return response.headers["Docker-Content-Digest"].removeprefix("sha256:")
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise Problem(f"cannot read the base image {tag}: {error}") from error
    except OSError as error:
        raise Problem(f"cannot read the base image {tag}: {error}") from error


def newest(versions):
    return max(versions, key=lambda version: [int(part) for part in version.split(".")])


# What the Containerfile pins


def version_of(piece, source):
    found = re.search(URLS[piece], source)
    if not found:
        raise Problem(f"{piece} is not in the Containerfile in the form this script knows")
    return found[1]


def images_of(source):
    """tag -> digest, from the comment above each FROM."""
    images = dict(re.findall(r"# hi/openjdk:(\S+)\nFROM \S+@sha256:([0-9a-f]{64})", source))
    if len(images) != 2:
        raise Problem("the Containerfile doesn't have its two base images, each below a '# hi/openjdk:<tag>' comment")
    return images


def jdk_of(source):
    return int(min(images_of(source), key=len))


def replace_url(source, piece, url, sha256):
    pattern = r"(ADD --checksum=sha256:)[0-9a-f]{64}( \\\n\s+)" + URLS[piece]
    changed, count = re.subn(pattern, lambda m: m[1] + sha256 + m[2] + url, source)
    if count != 1:
        raise Problem(f"cannot find {piece}'s ADD line in the Containerfile")
    return changed


def replace_images(source, jdk, digests):
    old = jdk_of(source)
    for suffix in ("", "-builder"):
        source = re.sub(
            rf"# hi/openjdk:{old}{suffix}\n(FROM \S+@sha256:)[0-9a-f]{{64}}",
            lambda m: f"# hi/openjdk:{jdk}{suffix}\n{m[1]}{digests[suffix]}",
            source,
        )
    return source


# What is newest


def latest_version(piece):
    if piece == "jdtls":
        milestone = newest(set(re.findall(r"milestones/(\d+\.\d+\.\d+)", text(JDTLS))))
        name = text(f"{JDTLS}{milestone}/latest.txt").strip()
        return re.fullmatch(r"jdt-language-server-(.+)\.tar\.gz", name)[1]
    if piece == "spring":
        # pre-releases have a date as their last number
        versions = json.loads(text(OPEN_VSX))["allVersions"]
        return newest(v for v in versions if re.fullmatch(r"\d+\.\d+\.\d{1,5}", v))
    return re.search(r"<release>(.+?)</release>", text(maven_folder(piece) + "maven-metadata.xml"))[1]


def maven_folder(piece):
    return MAVEN + {
        "lombok": "org/projectlombok/lombok/",
        "java-debug": "com/microsoft/java/com.microsoft.java.debug.plugin/",
    }[piece]


def download(piece, version):
    """The URL and SHA-256 of a version."""
    if piece == "jdtls":
        url = f"{JDTLS}{version.split('-')[0]}/jdt-language-server-{version}.tar.gz"
        return url, text(url + ".sha256").split()[0]
    if piece == "spring":
        url = f"{OPEN_VSX}/{version}/file/VMware.vscode-spring-boot-{version}"
        return url + ".vsix", text(url + ".sha256").split()[0]
    folder = maven_folder(piece)
    url = f"{folder}{version}/{folder.rstrip('/').split('/')[-1]}-{version}.jar"
    jar = fetch(url)
    if hashlib.sha1(jar).hexdigest() != text(url + ".sha1").split()[0]:  # no SHA-256 is published
        raise Problem(f"{url} doesn't match its published SHA-1")
    return url, hashlib.sha256(jar).hexdigest()


def images_for(jdk):
    digests = {suffix: image_digest(f"{jdk}{suffix}") for suffix in ("", "-builder")}
    if None in digests.values():
        raise Problem(f"Red Hat has no hi/openjdk:{jdk} with a builder image")
    return digests


def check_spring_plugins(version, lua, source):
    """The jdtls plugins a Spring Tools version wants must be the ones we copy and load."""
    package = json.loads(text(f"{OPEN_VSX}/{version}/file/package.json"))
    wanted = {Path(jar).name for jar in package["contributes"]["javaExtensions"]}
    loaded = set(re.findall(r'"/opt/spring/jdtls/(.+?\.jar)"', lua))
    missing = {jar for jar in wanted if jar not in source}
    if wanted != loaded or missing:
        raise Problem(
            f"Spring Tools {version} needs other jdtls plugins: {', '.join(sorted(wanted))}.\n"
            "Change them in the Containerfile and in `bundles` in languages/java/spring.lua, then run this again."
        )


# Commands


def survey(source):
    """piece -> (pinned, newest); equal when up to date."""
    jdk, pinned = jdk_of(source), images_of(source)
    digests = images_for(jdk)
    current = all(pinned[f"{jdk}{suffix}"] == digest for suffix, digest in digests.items())
    result = {"jdk": (f"{jdk} ({pinned[str(jdk)][:12]})", f"{jdk} ({digests[''][:12]})")}
    if not current and result["jdk"][0] == result["jdk"][1]:
        result["jdk"] = (result["jdk"][0], f"{jdk} (new builder image)")
    for piece in URLS:
        result[piece] = (version_of(piece, source), latest_version(piece))
    return result


def check(source):
    versions = survey(source)
    print(f"{'':11} {'pinned':24} newest")
    for piece, (pinned, latest) in versions.items():
        note = "" if pinned == latest else f"   <- {CHANGES[piece]}"
        print(f"{piece:11} {pinned:24} {latest}{note}")
    jdk = jdk_of(source)
    newer = [n for n in range(jdk + 1, jdk + 6) if image_digest(str(n))]
    if newer:
        print(f"\nNewer JDK: {', '.join(map(str, newer))}. Move with: update --jdk {newer[-1]}")
    behind = [piece for piece, (pinned, latest) in versions.items() if pinned != latest]
    print("\n" + (f"Behind: {', '.join(behind)}" if behind else "Everything is up to date."))
    return behind


def candidate(source, pieces, jdk=None):
    """The Containerfile with these pieces at their newest version."""
    if "jdk" in pieces:
        jdk = jdk or jdk_of(source)
        source = replace_images(source, jdk, images_for(jdk))
    for piece in URLS:
        if piece in pieces:
            version = latest_version(piece)
            if piece == "spring":
                check_spring_plugins(version, SPRING_LUA.read_text(), source)
            source = replace_url(source, piece, *download(piece, version))
    return source


def image_name(source):
    """As container/init.lua names it."""
    return "localhost/nvim-java:" + hashlib.sha256(source.encode()).hexdigest()[:12]


def build(source):
    print(f"Building {image_name(source)}. This takes a few minutes.", flush=True)
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder) / "Containerfile"
        file.write_text(source)
        log = subprocess.run(
            ["podman", "build", "--tag", image_name(source), "--file", file, folder],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            check=False,
        )
    if log.returncode:
        raise Problem("the image doesn't build:\n" + "\n".join(log.stdout.splitlines()[-25:]))


def verify(source):
    """Run java_verify.lua in this repo's Neovim config with an image of its own container."""
    print("Testing it with a Spring Boot project. This downloads its libraries first.", flush=True)
    folder = Path(tempfile.mkdtemp(prefix="java-update-")).resolve()
    project = folder / "java-update-check"
    container = f"nvim-java-{project.name}-{hashlib.sha256(str(project).encode()).hexdigest()[:8]}"
    podman = shutil.which("podman")
    try:
        shutil.copytree(REPO / "tools/java_verify_project", project)
        shutil.copytree(NVIM, folder / "config/nvim")
        (folder / "config/nvim/container/Containerfile").write_text(source)
        # Its own data and state, so that no session, lease or workspace of yours is touched.
        data = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "nvim"
        (folder / "data/nvim").mkdir(parents=True)
        for name in ("lazy", "mason", "site"):
            if (data / name).exists():
                (folder / "data/nvim" / name).symlink_to(data / name)
        # Podman keeps its connection and images in those folders too: give it the real ones.
        env, reset = dict(os.environ), []
        for variable, name in {"XDG_CONFIG_HOME": "config", "XDG_DATA_HOME": "data", "XDG_STATE_HOME": "state"}.items():
            reset.append(f"export {variable}='{env[variable]}'" if variable in env else f"unset {variable}")
            env[variable] = str(folder / name)
        shim = folder / "bin/podman"
        shim.parent.mkdir()
        shim.write_text("#!/bin/sh\n" + "\n".join(reset) + f"\nexec '{podman}' \"$@\"\n")
        shim.chmod(0o755)
        env.update(PATH=f"{shim.parent}:{env['PATH']}", JAVA_VERIFY_PROJECT=str(project))
        try:
            run = subprocess.run(
                ["nvim", "--headless", f"+luafile {REPO / 'tools/java_verify.lua'}"],
                cwd=project,
                env=env,
                timeout=900,
                check=False,
            )
        except subprocess.TimeoutExpired as error:
            raise Problem("the test didn't finish in 15 minutes") from error
        if run.returncode:
            raise Problem("the new versions don't work together; see the failed lines above")
    finally:
        subprocess.run([podman, "rm", "--force", "--ignore", container], capture_output=True, check=False)
        subprocess.run([podman, "volume", "rm", "--force", container], capture_output=True, check=False)
        shutil.rmtree(folder, ignore_errors=True)


def update(source, pieces, jdk):
    changed = candidate(source, pieces, jdk)
    if changed == source:
        return print("Nothing to update.")
    before, after = survey_pinned(source), survey_pinned(changed)
    changes = [f"{piece} {before[piece]} -> {after[piece]}" for piece in PIECES if before[piece] != after[piece]]
    print("\n".join(changes), flush=True)
    build(changed)
    verify(changed)
    CONTAINERFILE.write_text(changed)
    print(
        "\nUpdated the Containerfile. The image is built, so there is no wait later. Next:\n"
        "  git diff, then commit\n"
        "  chezmoi apply ~/.config/nvim, and close every Neovim that has a Java project open"
    )


def survey_pinned(source):
    images = images_of(source)
    pinned = {piece: version_of(piece, source) for piece in URLS}
    pinned["jdk"] = f"{jdk_of(source)} ({', '.join(digest[:12] for digest in images.values())})"
    return pinned


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command")
    commands.add_parser("check", help="compare what is pinned with what is newest (default)")
    updating = commands.add_parser("update", help="build, test, then change the Containerfile")
    updating.add_argument("pieces", nargs="*", metavar="piece", help=f"{', '.join(PIECES)}; all when left out")
    updating.add_argument("--jdk", type=int, metavar="N", help="move to this JDK")
    commands.add_parser("verify", help="build and test the versions pinned now")
    args = parser.parse_args()
    source = CONTAINERFILE.read_text()

    if args.command in ("update", "verify"):
        for tool in ("podman", "nvim"):
            if not shutil.which(tool):
                raise Problem(f"{tool} is not installed")
    if args.command == "update":
        unknown = set(args.pieces) - set(PIECES)
        if unknown:
            raise Problem(f"unknown: {', '.join(sorted(unknown))}. Pieces are {', '.join(PIECES)}")
        # --jdk alone changes only the JDK, so a problem has one possible cause
        pieces = set(args.pieces) | ({"jdk"} if args.jdk else set())
        update(source, pieces or set(PIECES), args.jdk)
    elif args.command == "verify":
        build(source)
        verify(source)
        print("\nEverything works.")
    else:
        check(source)


if __name__ == "__main__":
    try:
        main()
    except Problem as problem:
        sys.exit(f"\nStopped, nothing changed: {problem}")
    except KeyboardInterrupt:
        sys.exit("\nStopped, nothing changed.")
