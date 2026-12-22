# The firmware's version, from git, for the display and the Mac to show
# (docs/mockups/version.html). PlatformIO runs this before each build.
#   on the tag v0.2.0           -> 0.2.0
#   3 commits after v0.2.0      -> 0.2.0+3 (a1b2c3d)
#   no tag yet                  -> dev (a1b2c3d)
#   no git                      -> dev
import re
import subprocess


def version_from(describe):
    m = re.fullmatch(r"v(.+)-(\d+)-g([0-9a-f]+)", describe)
    if m:
        tag, ahead, commit = m.groups()
        return tag if ahead == "0" else f"{tag}+{ahead} ({commit})"
    if re.fullmatch(r"[0-9a-f]+", describe):
        return f"dev ({describe})"
    return "dev"


assert version_from("v0.2.0-0-ga1b2c3d") == "0.2.0"
assert version_from("v0.2.0-3-ga1b2c3d") == "0.2.0+3 (a1b2c3d)"
assert version_from("a1b2c3d") == "dev (a1b2c3d)"
assert version_from("") == "dev"


def git_describe(folder):
    try:
        return subprocess.run(
            ["git", "describe", "--tags", "--match", "v*", "--long", "--abbrev=7", "--always"],
            cwd=folder, capture_output=True, text=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return ""


try:
    Import("env")  # noqa: F821 (PlatformIO provides it)
except NameError:
    pass  # run directly, for the checks above
else:
    version = version_from(git_describe(env.subst("$PROJECT_DIR")))  # noqa: F821
    print(f"AiMeter firmware {version}")
    env.Append(CPPDEFINES=[("AIMETER_VERSION", env.StringifyMacro(version))])  # noqa: F821
