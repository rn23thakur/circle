#!/bin/sh -ve

# SPDX-FileCopyrightText: 2019-Present Christian Kußowski
# SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
#
# SPDX-License-Identifier: AGPL-3.0-or-later

SED=$(command -v gsed || command -v sed)

# Uses the copy in web-deps/ if there is one, and downloads the file otherwise
fetch() {
  if [ -f "web-deps/$1" ]; then
    cp "web-deps/$1" "$2"
  else
    # Give up on connections that hang, so that they are retried
    curl -fsSL --retry 5 --retry-all-errors --connect-timeout 20 --speed-limit 1000 --speed-time 30 -o "$2" "$3"
  fi
}

# Download prebuilt Vodozemac for web (must match the resolved vodozemac bindings)
version=$(yq ".packages.vodozemac.version" < pubspec.lock)
version=$(printf "%s" "$version" | tr -d '"')
fetch "vodozemac-web-${version}.zip" vodozemac-web.zip "https://github.com/famedly/dart-vodozemac/releases/download/v${version}/vodozemac-web.zip"
mkdir -p "./assets/vodozemac/$version/"
unzip -o -q vodozemac-web.zip 'vodozemac_bindings_dart*' -d "./assets/vodozemac/$version/"
rm vodozemac-web.zip
grep -qF "assets/vodozemac/${version}/" pubspec.yaml || "$SED" -i "\|- assets/sounds/|a\\    - assets/vodozemac/${version}/" pubspec.yaml
"$SED" -i "s/vodozemacVersion = '.*';/vodozemacVersion = '${version}';/" lib/config/app_config.dart

flutter pub get
dart compile js ./web/native_executor.dart -o ./web/native_executor.js -m

# Download native_imaging for web:
version=$(yq ".dependencies.native_imaging" < pubspec.yaml)
version=$(printf "%s" "$version" | tr -d '"^')
fetch "native_imaging-${version}.zip" native_imaging.zip "https://github.com/famedly/dart_native_imaging/releases/download/v${version}/native_imaging.zip"
unzip native_imaging.zip
mv js/* web/
rmdir js
rm native_imaging.zip

# Enable e2ee for LiveKit:
if [ -f web-deps/livekit-client-sdk-flutter.tar.gz ]; then
  tar -xzf web-deps/livekit-client-sdk-flutter.tar.gz
else
  for i in 1 2 3 4 5; do git clone --depth 1 https://github.com/livekit/client-sdk-flutter.git && break; sleep 5; done
fi
cd client-sdk-flutter
flutter pub get

# Patch so that LiveKit uses HKDF by default:
# Workaroudn for https://github.com/livekit/client-sdk-flutter/issues/974
"$SED" -i "s/{'name': 'PBKDF2'.toJS}/{'name': 'HKDF'.toJS}/g" web/e2ee.keyhandler.dart
"$SED" -i "s/getAlgoOptions('PBKDF2', salt)/getAlgoOptions('HKDF', salt)/g" web/e2ee.keyhandler.dart
"$SED" -i "s/{'name': 'PBKDF2'}/{'name': 'HKDF'}/g"           web/e2ee.utils.dart

# Patch so that data messages (used for captions) are decrypted with the key they were
# encrypted with. LiveKit uses the key number of the last message sent instead, which
# loses messages from anyone whose key was replaced because someone joined the call.
"$SED" -i "s/final decryptedData = await cryptor.decrypt(/cryptor.setKeyIndex(keyIndex);\n            &/" web/e2ee.worker.dart
[ "$(grep -c 'cryptor.setKeyIndex(keyIndex);' web/e2ee.worker.dart)" -ge 2 ]

dart compile js web/e2ee.worker.dart -o ../web/e2ee.worker.dart.js -m
cd ..
rm -rf client-sdk-flutter