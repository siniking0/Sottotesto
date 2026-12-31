#!/bin/bash
# ONNX Runtime di Microsoft (licenza MIT), dal pacchetto ufficiale NuGet: fa girare le reti che mettono a tempo i testi.
set -euo pipefail
curl -sSfL --retry 3 -o /tmp/o.zip https://www.nuget.org/api/v2/package/Microsoft.ML.OnnxRuntime/1.20.0
shasum -a 256 /tmp/o.zip
unzip -qo /tmp/o.zip 'runtimes/ios/*' -d /tmp/ort
unzip -qo /tmp/ort/runtimes/ios/native/onnxruntime.xcframework.zip -d /tmp/ort/x
mkdir -p Librerie
cp -R "$(find /tmp/ort/x -name onnxruntime.xcframework -type d | head -1)" Librerie/
