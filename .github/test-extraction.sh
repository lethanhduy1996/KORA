#!/bin/bash
set -euo pipefail
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/Sources/Check"
# Reuse the exact dependency already compiled by Xcode, without another fetch.
checkout="$TMPDIR/Feather/iphoneos/SourcePackages/checkouts/ZIPFoundation"
test -f "$checkout/Package.swift"
ln -s "$checkout" "$temp/ZIPFoundation"
cat > "$temp/Package.swift" <<'SWIFT'
// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Check", platforms: [.macOS(.v13)],
    dependencies: [.package(path: "ZIPFoundation")],
    targets: [.executableTarget(name: "Check", dependencies: [.product(name: "ZIPFoundation", package: "ZIPFoundation")])])
SWIFT
sed '/^struct KoraInspectionView:/,$d' Feather/Views/TabView/KoraInspectionView.swift > "$temp/Sources/Check/main.swift"
cp Feather/Backend/Kora/KoraFileRules.swift Feather/Backend/Kora/KoraPack.swift "$temp/Sources/Check/"
cat >> "$temp/Sources/Check/main.swift" <<'SWIFT'
func exercise(_ url: URL) throws {
    let report = try KoraReport.inspect(url)
    let folder = try KoraReport.unpack(url)
    print("EXTRACT", url.lastPathComponent, report.count, report.expanded, folder.path)
    guard FileManager.default.fileExists(atPath: folder.path) else { fatalError("Missing folder") }
}
let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let sample = base.appendingPathComponent("Bộ mẫu", isDirectory: true)
try FileManager.default.createDirectory(at: sample, withIntermediateDirectories: false)
let note = sample.appendingPathComponent("Ghi chú.txt")
try Data("Chào KORA".utf8).write(to: note)
try KoraPack.create([sample], target: base.appendingPathComponent("Tệp.zip"), root: base, compress: true)
try exercise(base.appendingPathComponent("Tệp.zip"))
let roundTrip = try Data(contentsOf: base.appendingPathComponent("Giải nén Tệp/Bộ mẫu/Ghi chú.txt"))
precondition(roundTrip == Data("Chào KORA".utf8))
print("KORA ZIP creation and extraction passed")
for arg in CommandLine.arguments.dropFirst() {
    do { try exercise(URL(fileURLWithPath: arg)) }
    catch { print(error.localizedDescription); exit(1) }
}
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
for name,folder in [('Demo.zip','Demo'),('Demo.zip','Demo (2)'),('App.ipa','App')]:
    with zipfile.ZipFile(name) as z:
        for item in z.infolist():
            if not item.is_dir():
                assert (Path('Giải nén '+folder)/item.filename).read_bytes()==z.read(item),item.filename
        print('Verified extracted bytes:',folder,len(z.infolist()))
PY
