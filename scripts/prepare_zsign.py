"""Make the pinned single-profile signer respect the removal setting throughout signing."""
from pathlib import Path
import hashlib

source = Path(__file__).resolve().parents[1] / "Zsign/src/bundle.cpp"
replacements = [
    ("if (bRemoveProvision) {", "if (!bRemoveProvision) {"),
    ("GetNodeChangedFiles(jvRoot, bRemoveProvision);", "GetNodeChangedFiles(jvRoot, !bRemoveProvision);"),
    ('bRemoveProvision ? "NO" : "YES"', 'bRemoveProvision ? "YES" : "NO"')
]

def prepare(path=source):
    current = path.read_bytes()
    # Allow rerunning a build. Never overwrite another revision or local edits.
    original = current
    for old, new in replacements:
        original = original.replace(new.encode(), old.encode())
    oid = hashlib.sha1(b"blob %d\0" % len(original) + original).hexdigest()
    if oid != "e41613ba5992f7d58af12b53d6de269e1632ae76":
        raise SystemExit("Unexpected Zsign/src/bundle.cpp. Review the submodule revision before building.")
    patched = original
    for old, new in replacements:
        if patched.count(old.encode()) != 1:
            raise SystemExit("Cannot locate provisioning flag: " + old)
        patched = patched.replace(old.encode(), new.encode())
    if current != patched:
        path.write_bytes(patched)
    print("Zsign profile handling verified")

if __name__ == "__main__":
    prepare()
