#!/bin/bash

# This script is invoked by xcodegen for running post commands

set -euo pipefail

# Move file header template in project shared data folder
cp IDETemplateMacros.plist ../../ElementX.xcodeproj/xcshareddata/

# XcodeGen omits `package =` on local SPM product dependencies. Xcode then reports
# "Missing package product 'Compound'" (and can fail the rest of the graph, e.g. Lottie).
python3 - <<'PY'
from pathlib import Path
import re

pbx_path = Path("../../ElementX.xcodeproj/project.pbxproj")
text = pbx_path.read_text()

match = re.search(
    r'^(\t+)([A-F0-9]{24}) /\* XCLocalSwiftPackageReference "compound-ios" \*/ = \{$',
    text,
    re.MULTILINE,
)
if not match:
    raise SystemExit("error: compound-ios XCLocalSwiftPackageReference not found in pbxproj")

package_id = match.group(2)

pattern = re.compile(
    r"(isa = XCSwiftPackageProductDependency;\n)"
    r"((?:\t+package = [A-F0-9]{24} /\* XCLocalSwiftPackageReference \"compound-ios\" \*/;\n)?)"
    r"(\t+)(productName = Compound;)"
)

def replacer(m: re.Match[str]) -> str:
    indent = m.group(3)
    package_line = (
        f"{indent}package = {package_id} "
        f'/* XCLocalSwiftPackageReference "compound-ios" */;\n'
    )
    return m.group(1) + package_line + indent + m.group(4)

new_text, count = pattern.subn(replacer, text)
if count == 0:
    raise SystemExit("error: no Compound package product dependencies found to patch")

if new_text != text:
    pbx_path.write_text(new_text)
    print(f"Linked {count} Compound product dependenc{'y' if count == 1 else 'ies'} to compound-ios")
PY
