#!/bin/bash
# Builds MediaRemoteAdapter.framework from Vendor/mediaremote-adapter with clang
# (no CMake needed) and copies it plus the Perl script into the app's Resources.
# Runs as a Run Script build phase of the EasyNotch target.
set -euo pipefail

SRC="${SRCROOT}/Vendor/mediaremote-adapter"
OUT_DIR="${DERIVED_FILE_DIR}/MediaRemoteAdapter"
FW="${OUT_DIR}/MediaRemoteAdapter.framework"
DEST="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
STAMP="${OUT_DIR}/.stamp"

mkdir -p "${OUT_DIR}" "${DEST}"

# Rebuild only when a vendored source changed
NEWEST=$(find "${SRC}" -type f -newer "${STAMP}" 2>/dev/null | head -1 || true)
if [[ ! -f "${STAMP}" || -n "${NEWEST}" ]]; then
    echo "Building MediaRemoteAdapter.framework"
    rm -rf "${FW}"
    mkdir -p "${FW}/Versions/A/Resources"

    ARCH_FLAGS=()
    for arch in ${ARCHS}; do ARCH_FLAGS+=(-arch "${arch}"); done

    xcrun clang -dynamiclib -fobjc-arc -fvisibility=default -O2 \
        "${ARCH_FLAGS[@]}" \
        -mmacosx-version-min="${MACOSX_DEPLOYMENT_TARGET}" \
        -isysroot "${SDKROOT}" \
        -I"${SRC}/include" -I"${SRC}/src" \
        "${SRC}"/src/adapter/*.m "${SRC}"/src/private/*.m "${SRC}"/src/utility/*.m \
        -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
        -install_name "@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter" \
        -o "${FW}/Versions/A/MediaRemoteAdapter"

    cat > "${FW}/Versions/A/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
    <key>CFBundleName</key><string>MediaRemoteAdapter</string>
    <key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
    <key>CFBundlePackageType</key><string>FMWK</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>0.1.0</string>
</dict>
</plist>
PLIST

    ln -sfn A "${FW}/Versions/Current"
    ln -sfn Versions/Current/MediaRemoteAdapter "${FW}/MediaRemoteAdapter"
    ln -sfn Versions/Current/Resources "${FW}/Resources"

    codesign --force --sign - "${FW}"
    touch "${STAMP}"
fi

rm -rf "${DEST}/MediaRemoteAdapter.framework"
cp -R "${FW}" "${DEST}/"
cp "${SRC}/bin/mediaremote-adapter.pl" "${DEST}/mediaremote-adapter.pl"
