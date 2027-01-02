#!/bin/bash
# Baut build/TouchDeck.app und legt sie nach /Applications. Mit "./build.sh --start" wird sie danach gestartet.
# "./build.sh --dist" baut nur build/TouchDeck-Mac.zip zur Weitergabe (mit dem eigenen Zertifikat signiert, ohne Installation).
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
# Gebaute Plugins müssen weiterlaufen.
tools/abi.sh
APP=build/TouchDeck.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
BIN=$(swift build -c release --show-bin-path)
cp "$BIN/TouchDeck" "$APP/Contents/MacOS/"
# TouchDeckKit teilen sich App und Plugins; die Plugins liegen einzeln in PlugIns.
mkdir -p "$APP/Contents/Frameworks" "$APP/Contents/PlugIns"
cp "$BIN/libTouchDeckKit.dylib" "$APP/Contents/Frameworks/"
# Nur was es noch gibt: Im Bauordner bleiben Bibliotheken früherer Plugins liegen.
for V in Plugins/*/lib*Plugin.version; do N=$(basename "$V" .version); cp "$BIN/$N.dylib" "$APP/Contents/PlugIns/" || { echo "❌ Plugin fehlt: $N"; exit 1; }; done
# Die Versionen liegen in Resources: In PlugIns duldet die Signatur nur Programmteile.
mkdir -p "$APP/Contents/Resources/Plugins"
for P in "$APP"/Contents/PlugIns/lib*Plugin.dylib; do
  N=$(basename "$P" .dylib)
  cp Plugins/*/"$N.version" "$APP/Contents/Resources/Plugins/" || { echo "❌ Version fehlt: $N"; exit 1; }
done
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/TouchDeck"
# Lizenzen der übernommenen Fremdbestandteile; fehlt eine Datei, bricht der Bau ab.
mkdir -p "$APP/Contents/Resources"
{
  printf 'TouchDeck enthält Code nach Vorlage der folgenden Projekte.\n\n'
  printf '== Stats (https://github.com/exelban/stats): SMC-Zugriff, Sensorschlüssel, Messverfahren ==\n\n'
  cat Lizenzen/Stats.txt
  printf '\n== Material Design Icons (https://pictogrammers.com), Symbolauswahl ==\n\n'
  cat Lizenzen/MaterialDesignIcons.txt
  printf '\n'
  cat Lizenzen/Apache-2.0.txt
  printf '\n== Simple Icons (https://simpleicons.org), Markenzeichen in der Symbolauswahl ==\n'
  printf 'Die Marken gehören ihren Inhabern.\n\n'
  cat Lizenzen/SimpleIcons.txt
} > build/THIRD-PARTY-LICENSES.txt
{
  printf '\n== Wetterdaten ==\n\nDeutscher Wetterdienst (DWD), abgerufen über Bright Sky (https://brightsky.dev).\n'
  printf 'Sonnenstunden: Open-Meteo (https://open-meteo.com), Daten unter CC BY 4.0, Modell ECMWF IFS.\n'
  printf 'Luftqualität und Pollen: Copernicus Atmosphere Monitoring Service (CAMS), über Open-Meteo, CC BY 4.0.\n'
  printf 'Abfahrten: Transitous, Quellen und Lizenzen der Fahrpläne: https://transitous.org/sources/ – Haltestellen © OpenStreetMap-Mitwirkende (ODbL).\n'
} >> build/THIRD-PARTY-LICENSES.txt
cp build/THIRD-PARTY-LICENSES.txt "$APP/Contents/Resources/"
cp Resources/TouchDeck.icns Hilfe.md CHANGELOG.md "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/Symbole"
cp Resources/Symbole/mdi.json Resources/Symbole/si.json "$APP/Contents/Resources/Symbole/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>TouchDeck</string>
  <key>CFBundleIconFile</key><string>TouchDeck</string>
  <key>CFBundleIdentifier</key><string>com.haukedressler.touchdeck</string>
  <key>CFBundleExecutable</key><string>TouchDeck</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>4.17</string>
  <key>CFBundleVersion</key><string>417</string>
  <key>CFBundleDevelopmentRegion</key><string>de</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSLocalNetworkUsageDescription</key><string>TouchDeck liest Werte aus Home Assistant und der FRITZ!Box, schaltet Geräte im Heimnetz und steuert das Mischpult.</string>
  <key>NSAudioCaptureUsageDescription</key><string>TouchDeck zeigt das Spektrum der Musik, die Spotify gerade spielt. Nichts wird aufgenommen oder gespeichert.</string>
  <key>NSMicrophoneUsageDescription</key><string>Auf Wunsch zeigt TouchDeck Pegel zur Musik im Raum. Nichts wird aufgenommen oder gespeichert.</string>
  <key>NSContactsUsageDescription</key><string>TouchDeck zeigt in der Nachrichten-Kachel Namen statt Telefonnummern.</string>
  <key>NSAppleEventsUsageDescription</key><string>TouchDeck steuert die Spotify-App und zeigt den laufenden Titel.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>TouchDeck zeigt die neuesten Dateien im Ordner „Downloads“ und öffnet sie beim Antippen.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>TouchDeck zeigt deine Termine und ein Monatsblatt an. Es ändert nichts am Kalender.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Installation und Release tragen dieselbe Signatur, ein eigenes Zertifikat ohne persönliche Angaben. Nur so
# gelten Eingabeüberwachung, Bedienungshilfen und Automation nach Updates weiter (Wechsel = neu freigeben).
ID=$(security find-identity -p codesigning | awk -F'"' '/TouchDeck Signatur/ {print $2; exit}')
[[ -n "$ID" ]] || { echo "❌ Zertifikat „TouchDeck Signatur“ fehlt."; exit 1; }
codesign --force --sign "$ID" "$APP"/Contents/Frameworks/*.dylib "$APP"/Contents/PlugIns/*.dylib
codesign --force --sign "$ID" "$APP"
"$APP/Contents/MacOS/TouchDeck" --plugins || { echo "❌ Ein Plugin lädt nicht."; exit 1; }
if [[ "${1:-}" == "--dist" ]]; then
  rm -f build/TouchDeck-Mac.zip
  ditto -c -k --keepParent "$APP" build/TouchDeck-Mac.zip
  echo "Gebaut: build/TouchDeck-Mac.zip"
  exit 0
fi
echo "Gebaut: $APP (Signatur: $ID)"
ZIEL=/Applications/TouchDeck.app
rm -rf "$ZIEL"
ditto "$APP" "$ZIEL"
echo "Installiert: $ZIEL"
if [[ "${1:-}" == "--start" ]]; then open "$ZIEL"; fi
