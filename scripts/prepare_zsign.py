"""Apply the profile setting and sign each app extension with its checked grants."""
from pathlib import Path
import hashlib

source = Path(__file__).resolve().parents[1] / "Zsign/src/bundle.cpp"
sign = "macho.Sign(m_pSignAsset, bForceSign, strBundleId, strInfoSHA1, strInfoSHA256, strCodeResData)"
extension_sign = """string koraSaved;
    const bool koraExtension = ZFile::IsPathSuffix(strFolder, ".appex");
    if (koraExtension) {
        if (strBundleId.empty() || strBundleId.find_first_not_of("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-") != string::npos) return false;
        const string plan = m_strAppFolder + ".kora-plans/" + strBundleId + ".plist";
        if (!ZFile::ReadFile(plan.c_str(), koraSaved) || koraSaved.empty()) return false;
        koraSaved.swap(m_pSignAsset->m_strEntitleData);
    }
    const bool koraSigned = """ + sign + """;
    if (koraExtension) koraSaved.swap(m_pSignAsset->m_strEntitleData);
    if (!koraSigned) {"""
replacements = [
    ("if (!" + sign + ") {", extension_sign),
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
