#!/bin/bash
set -euo pipefail
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/Sources/Check"
cat > "$temp/Package.swift" <<'SWIFT'
// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Check", platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/weichsel/ZIPFoundation", exact: "0.9.20")],
    targets: [.executableTarget(name: "Check", dependencies: [.product(name: "ZIPFoundation", package: "ZIPFoundation")])])
SWIFT
sed '/^struct KoraInspectionView:/,$d' Feather/Views/TabView/KoraInspectionView.swift > "$temp/Sources/Check/main.swift"
sed '/^struct KoraTextFile:/,$d' Feather/Views/TabView/KoraDisk.swift > "$temp/Sources/Check/KoraDisk.swift"
cat >> "$temp/Sources/Check/main.swift" <<'SWIFT'
func exercise(_ url: URL) throws {
    let report = try KoraReport.inspect(url)
    let folder = try KoraReport.unpack(url)
    print("EXTRACT", url.lastPathComponent, report.count, report.expanded, folder.path)
    guard FileManager.default.fileExists(atPath: folder.path) else { fatalError("Missing folder") }
}
for arg in CommandLine.arguments.dropFirst() {
    do { try exercise(URL(fileURLWithPath: arg)) }
    catch { print(error.localizedDescription); exit(1) }
}
let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let sample = base.appendingPathComponent("Giải nén Demo", isDirectory: true)
let zip = try KoraDisk.compress([sample.appendingPathComponent("folder 1"), sample.appendingPathComponent("empty")], into: base)
try exercise(zip)
let project = base.appendingPathComponent("Giải nén App/Payload/Feather.app", isDirectory: true)
let backup = try KoraDisk.compress([project], into: base, project: true)
try exercise(backup)
SWIFT
cp packages/KORA.ipa "$temp/App.ipa"
cd "$temp"
python3 - <<'PY'
import zipfile
with zipfile.ZipFile('Demo.zip','w',zipfile.ZIP_DEFLATED) as z:
    for i in range(61):
        z.writestr(f'folder {i%4}/tệp-{i}.txt',b'a'*(i*300))
    z.writestr('empty',b'')
    z.writestr('asset.bin',b'X'*(72189076-sum(x.file_size for x in z.infolist())))
PY
swift run Check "$temp/Demo.zip" "$temp/App.ipa" "$temp/Demo.zip"
python3 - <<'PY'
from pathlib import Path
import zipfile
assert Path('Giải nén Tệp KORA/folder 1/tệp-1.txt').read_bytes() == b'a'*300
assert Path('Giải nén Feather.app/Payload/Feather.app/Info.plist').read_bytes() == Path('Giải nén App/Payload/Feather.app/Info.plist').read_bytes()
for name,folder in [('Demo.zip','Demo'),('Demo.zip','Demo (2)'),('App.ipa','App')]:
    with zipfile.ZipFile(name) as z:
        for item in z.infolist():
            if not item.is_dir():
                assert (Path('Giải nén '+folder)/item.filename).read_bytes()==z.read(item),item.filename
        print('Verified extracted bytes:',folder,len(z.infolist()))
PY
