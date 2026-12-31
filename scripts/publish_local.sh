#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHANNEL="${ROOT}/.tmp-forge-channel"
PROJECT="${ROOT}/.tmp-consumer"
rm -rf "${CHANNEL}" "${PROJECT}"
mkdir -p "${CHANNEL}" "${PROJECT}"
(cd "${ROOT}" && pixi publish --target-channel "file://${CHANNEL}")
cat > "${PROJECT}/pixi.toml" <<TOML
[workspace]
name = "mojo-asciichart-consumer"
channels = ["file://${CHANNEL}", "https://conda.modular.com/max", "conda-forge"]
platforms = ["osx-arm64", "linux-64", "linux-aarch64"]
[dependencies]
mojo-asciichart = "*"
mojo = ">=1.3.0,<1.4.0"
TOML
cat > "${PROJECT}/main.mojo" <<'MOJO'
from asciichart import plot
from std.collections import List

def main() raises:
    var series = List[Float64]()
    series.append(1.0)
    series.append(2.0)
    series.append(3.0)
    series.append(2.5)
    series.append(4.0)
    var chart = plot(series)
    print(chart)
    print("ok")
MOJO
(cd "${PROJECT}" && pixi install && pixi run mojo run main.mojo)
echo OK
