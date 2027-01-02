# Release Log

## 4.30 – 02.01.2027
### Neu
- Ersatz bei Ausfall für alle Kacheln, die eine Verbindung brauchen: stehen lassen, Platz freigeben oder ein anderes Modul zeigen

## 4.23 – 02.01.2027
### Neu
- Einzelne Plugins lassen sich erneuern, ohne die ganze App: TouchDeck fragt, lädt nur das Plugin und startet neu

## 4.22 – 02.01.2027
### Neu
- Spotify: eigene Warteschlange für Titel und ganze Alben, mit Umsortieren, Entfernen und Leeren. Dafür einmal neu anmelden (App → Plugins → Spotify)

## 4.21 – 02.01.2027
### Neu
- Spotify: je Kachel Reihenfolge der Bereiche, Start, Sortierung, Umfang, Liste oder Raster, Schriftgröße und Rückkehr einstellbar

## 4.20 – 02.01.2027
### Neu
- Spotify: Seiten für Künstler, Alben und Playlists mit großem Cover; beim Künstler Alben, Singles und Compilations, neueste zuerst
- Spotify: Suche mit Filtern, „Mehr laden“ und den letzten Suchwörtern; Titel mit „+“ einreihen
### Besser
- Spotify: „Zurück“ landet an derselben Stelle der Liste; größere Tippziele

## 4.19 – 02.01.2027
### Besser
- Spotify: Die Pegelbalken liegen groß hinter der ganzen Kachel; nur hinter der Titelliste oder als schmaler Streifen bleiben sie wählbar

## 4.18 – 02.01.2027
### Neu
- Spotify: Neue Ansicht mit großem Cover und den Titeln des Albums oder den nächsten Titeln; je Kachel einstellbar
### Behoben
- Spotify: „Zuletzt gehört“ zeigt wirklich zuerst das Neueste und keine Alben mehr, aus denen nur ein einzelner Titel lief
- Spotify: Ein etwas längerer Tipp auf Künstler, Album oder Playlist öffnet jetzt, statt sofort zu spielen
- Spotify: Kommt eine Liste nicht an, steht dort der Grund, und Antippen versucht es erneut
### Besser
- Deutlich weniger Arbeitsspeicher: Die Verlaufskurven der Messwert- und Home-Assistant-Kacheln werden sparsamer gezeichnet
- Spotify fragt viel seltener beim Dienst nach; Künstler stehen in der Suche oben

## 4.17 – 02.01.2027
### Neu
- Spotify: Unter „Geräte“ in der Kachel wählst du, wo die Musik spielt (Mac, Lautsprecher, Alexa, Handy)

## 4.16 – 02.01.2027
### Besser
- Deutlich weniger Prozessorlast: Die Timer-Kachel zeichnet nur noch, wenn sich die Anzeige ändert, und die Spotify-Balken bewegen sich, ohne das ganze Fenster neu anzuordnen

## 4.15 – 02.01.2027
### Besser
- „Mac“ und „Uhr und Timer“ stehen in der Plugin-Liste als je ein Plugin mit einem Schalter

## 4.14 – 01.01.2027
### Neu
- Spotify: Lautstärke direkt in der Kachel mit Balken und Leiser/Lauter; bei Wiedergabe auf anderen Geräten (z. B. Alexa) wird deren Lautstärke geregelt
### Besser
- Zwei Sammel-Plugins: „Mac“ (Messwerte, Akku, Speicher, Programme, Ton, Downloads, Zwischenablage) und „Uhr und Timer“; Kacheln, Schalter und Einstellungen bleiben, wie sie sind

## 4.13 – 01.01.2027
### Besser
- Weniger Prozessorlast: Messwerte, Laufwerke, Ton, Mischpult und Home Assistant melden sich gemeinsam einmal je Sekunde, statt jedes für sich das Fenster neu anordnen zu lassen

## 4.12 – 01.01.2027
### Besser
- Bei verdeckter Menüleiste liegt das Deck auch über den Einblendungen von Menüleisten-Verwaltern wie Barbee
### Behoben
- Auf einen anderen Bildschirm gezogen, schrumpft das Fenster nicht mehr zu einem kleinen Streifen

## 4.11 – 01.01.2027
### Besser
- „Was ist neu“ steht nicht mehr im Menü; die Release Notes öffnen sich über „Version“ in der Titelleiste oder in der Mac-Menüleiste

## 4.10 – 01.01.2027
### Behoben
- Tasten ab der sechsten Spalte eines Tastenfelds lassen sich wieder verschieben, bearbeiten und entfernen; Ordner dort öffnen wieder

## 4.09 – 01.01.2027
### Besser
- Der Vollbildmodus entfällt; „Mac-Menüleiste verdecken“ bleibt. Wer im Vollbild gestartet hat, startet jetzt mit verdeckter Menüleiste

## 4.08 – 01.01.2027
### Besser
- „Version“ öffnet nur die Release Notes, ohne die Kapitelliste; in der Hilfe stehen sie nicht mehr zusätzlich

## 4.07 – 01.01.2027
### Besser
- Menü neu geordnet und ohne Doppeltes: Neben „Hilfe“, „Version“, „Bearbeiten“ und „Vollbild“ in der Titelleiste stehen diese Punkte nicht noch einmal im Menü
- „Einrichtung“ entfällt im Menü, alles steht unter „Einstellungen“
- „Freigaben“ heißt jetzt „Berechtigungen“ und steht in den Einstellungen; im Menü nur, wenn etwas fehlt

## 4.06 – 01.01.2027
### Behoben
- Hinweise, Update-Fragen und andere Fenster von TouchDeck rutschen nicht mehr hinter das Deck

## 4.05 – 01.01.2027
### Neu
- Kachel „Auto (Volvo)“: Ladestand, Reichweite, Laden, Schloss, offene Türen und Warnungen, mit Tasten für Schloss und Klima; über die Volvo-Integration von Home Assistant
### Besser
- FRITZ!Box-Kachel deutlich besser lesbar, von Ole Kauffmann

## 4.04 – 01.01.2027
### Besser
- Das Mischpult Allen & Heath SQ ist jetzt ein eigenes Plugin. Damit sind alle Funktionen Plugins; Layouts, Tasten und die Adresse des Pults bleiben erhalten

## 4.03 – 01.01.2027
### Besser
- Plugins laufen künftig auch mit neueren Versionen weiter, ohne neu gebaut zu werden
- Deutlich offenere Plugin-Schnittstelle, unter anderem selbst gezeichnete Tasten. Eigene Plugins von früher müssen einmal neu gebaut werden

## 4.02 – 01.01.2027
### Besser
- Home Assistant ist jetzt ein eigenes Plugin mit Kachel, Tasten, Thermostat und Anmeldung

## 4.01 – 01.01.2027
### Besser
- Uhr, Mac-Messwerte und Speicher sind jetzt eigene Plugins und lassen sich einzeln abschalten

## 4.00 – 01.01.2027
### Neu
- Plugin „FRITZ!Box“: Download, Upload, Auslastung und Verlauf der Internetverbindung, von Ole Kauffmann
### Besser
- Plugins stehen in den Einstellungen und unter „+ Neu“ alphabetisch, von Ole Kauffmann

## 3.99 – 01.01.2027
### Neu
- „Spotify“ ist ein eigenes Plugin, mit Kachel, Tasten, Anmeldung und eigenen Freigaben; Deine Einstellungen werden übernommen

## 3.98 – 01.01.2027
### Neu
- „Microsoft Teams“ ist ein eigenes Plugin; Plugins können jetzt auch eigene Tasten und Sequenzschritte mitbringen

## 3.97 – 01.01.2027
### Neu
- „Wetter und Flugampel“ ist ein eigenes Plugin; Ort, Vorschau und Grenzwerte stehen unter „Plugins“ und werden übernommen
### Besser
- Drohnenwetter ist jetzt ein Schalter beim Wetter statt eines eigenen Eintrags

## 3.96 – 01.01.2027
### Neu
- Eigene Plugins mit Schalter und Version: Zwischenablage, Programme nach Last, Downloads, Time Machine, Akkustand, Lautstärke

## 3.95 – 01.01.2027
### Neu
- „Kalender und Termine“ ist ein eigenes Plugin, mit Schalter und Version

## 3.94 – 01.01.2027
### Neu
- „Abfahrten (Bus und Bahn)“ und „Timer und Countdown“ sind eigene Plugins, mit Schalter und Version
### Besser
- Plugin-Schnittstelle 3: Selbst gebaute Plugins einmal neu bauen

## 3.93 – 01.01.2027
### Besser
- Plugins stehen als eingeklappte Liste; Aufklappen zeigt die Einstellungen direkt darunter, ohne Unterseite

## 3.92 – 01.01.2027
### Behoben
- Spotify: Auch wenn die Musik auf diesem Mac läuft, stehen Album, Jahr, Fortschritt und „Als Nächstes“ über den Balken

## 3.91 – 01.01.2027
### Behoben
- Claude-Verbrauch (Plugin 1.01): In kleinen Kacheln ragte der Inhalt oben hinaus und die Woche war abgeschnitten
- Timer: In kleinen Kacheln bleibt der Titel lesbar

## 3.90 – 01.01.2027
### Neu
- Jedes Plugin hat eine eigene Version (Einstellungen → Plugins). Eine erlaubte eigene Fassung mit höherer Version ersetzt die mitgelieferte, ohne neue App
- Ein Ordner für alle Plugins: „Mitgeliefert“ und „Eigene“

## 3.80 – 01.01.2027
### Besser
- Alle Plugins stehen auf einer Seite: Einstellungen → Plugins, mit Schalter, Einrichtung und eigenen Plugins
- Einheitliche Namen: Funktionspakete heißen überall „Plugin“, die Felder auf den Seiten „Kachel“

## 3.70 – 01.01.2027
### Neu
- Einstellungen → Plugins: zeigt die mitgelieferten Plugins; eigene lassen sich hinzufügen, erlauben und entfernen
- Beispiel-Plugin im Quellcode als Vorlage für eigene Kacheln
### Besser
- Plugins melden Kacheln, Einstellungen, Freigaben und Antipp-Ziel selbst an; Deine Layouts bleiben unverändert

## 3.60 – 01.01.2027
### Besser
- Synology, Claude-Verbrauch, DEVONthink-Backup und Nachrichten sind jetzt eigene Plugins in der App. Bedienung und Einstellungen bleiben gleich; es ist der erste Schritt zu Plugins für alle Module

## 3.50 – 01.01.2027
### Neu
- Das Deck lässt sich an einen Bildschirmrand heften; nur eine Lasche bleibt sichtbar (Menü oder Einstellungen → Allgemein). Beitrag von Ole Kauffmann

## 3.40 – 01.01.2027
### Neu
- SQ-Tasten: „Sel“ (bisher „Kanal wählen“) und neu „Mix (Sends on Fader)“; beides auch als Geste
- Kanalzug und Faderbank: auf Wunsch Tasten für Sel und Sends on Fader
- SoftKeys und FX-Wähltasten: Auswahl, Reihenfolge und Beschriftung je Taste

## 3.30 – 01.01.2027
### Neu
- Einzeltaste: eine Taste als eigener Baustein, ohne Tastenfeld

## 3.20 – 01.01.2027
### Neu
- SQ-Mix & Layer (bisher „Ansichtstasten“): Tasten für LR, Aux- und FX-Mixe und für die Layer A–F
- Faderbank und auf Wunsch Meterbridge zeigen den gewählten Layer; die Pult-Ebene kann mitschalten und übernommen werden
- Jede Taste einzeln belegbar, sortierbar und beschriftbar

## 3.12 – 01.01.2027
### Besser
- Bearbeiten: Das ganze Tastenfeld lässt sich auch bei gewählter Taste entfernen

## 3.11 – 01.01.2027
### Behoben
- Rückfragen erschienen auf dem Hauptbildschirm statt über dem Deck; die App wirkte dann wie eingefroren

## 3.10 – 01.01.2027
### Neu
- Wischen nach links oder rechts an der Maus wechselt die Seite
### Behoben
- Das Mausrad kam bei Listen, Reglern und Drehknöpfen nicht an

## 3.03 – 01.01.2027
### Behoben
- Synology: Die Volumes stehen jetzt fest unten, nur die Backup-Aufgaben werden geschoben

## 3.02 – 01.01.2027
### Behoben
- Speicher: In niedrigen Kacheln ragten die Ringe oben heraus; sie richten sich jetzt nach dem Platz

## 3.01 – 01.01.2027
### Besser
- Fehlgeschlagene oder überfällige Sicherungen stehen bei Time Machine und Synology rot hinterlegt

## 3.00 – 01.01.2027
### Neu
- Antippen einer Kachel öffnet die passende App, Webseite oder Einstellung; je Kachel änderbar
- Time Machine zeigt je Ziel, wenn die letzte Sicherung fehlgeschlagen ist, und blinkt dann

## 2.95 – 01.01.2027
### Besser
- Synology sagt bei zweistufiger Anmeldung, was zu tun ist; Anfragen stehen mit Dauer und Ergebnis im Systemprotokoll

## 2.94 – 01.01.2027
### Behoben
- Synology: QuickConnect-Adressen werden erreicht; Fehlermeldung nennt Ziel und Grund

## 2.93 – 01.01.2027
### Besser
- „+ Neu“ ist nach Modulen gegliedert

## 2.92 – 01.01.2027
### Besser
- Pegel im Hintergrund deutlicher

## 2.91 – 01.01.2027
### Besser
- Spotify auf anderen Geräten: Pegel groß im Hintergrund hinter Titel und Fortschritt

## 2.90 – 01.01.2027
### Neu
- Kachel „Nachrichten und WhatsApp“: gemeinsame Chatliste mit Ungelesenen; Text erst beim Antippen

## 2.81 – 01.01.2027
### Besser
- Spotify: Alben und Künstler zeigen das zuletzt Gehörte zuerst, auch nicht Gespeichertes; der Reiter „Zuletzt“ entfällt

## 2.80 – 01.01.2027
### Neu
- Kachel „Synology NAS“: Hyper-Backup-Aufgaben mit Stand und Fortschritt, Speicherplatz und Plattenzustand

## 2.70 – 01.01.2027
### Neu
- DEVONthink-Backup: Stand jeder Datenbank mit Gesamtbalken und Anzahl gesicherter Datenbanken (ab DTBackup 1.80)

## 2.61 – 01.01.2027
### Behoben
- Pegel wirkten basslastig: Höhen werden jetzt ausgeglichen dargestellt

## 2.60 – 01.01.2027
### Neu
- Schalter unter „App → Module → Spotify“: Spotify beim Anmelden und beim Start von TouchDeck ausblenden

## 2.51 – 01.01.2027
### Behoben
- Nach dem Starten eines Titels, Albums oder Künstlers springt die Spotify-Kachel zurück zu den Pegeln
- Spotify schiebt beim Abspielen nicht mehr sein Fenster nach vorn

## 2.50 – 01.01.2027
### Neu
- Spotify auf anderen Geräten: auf Wunsch echte Pegel über das Mikrofon („Mithören“), Mikrofon wählbar
- Release Notes mit einem Klick auf die Version in der Titelleiste des Fensters

## 2.40 – 01.01.2027
### Neu
- Spotify auf Alexa oder anderem Gerät: Anzeige mit Gerät, Titel, Album, Fortschritt und dem nächsten Titel
- Dort bewegte Balken als Optik (nachempfunden, nicht zum Klang)

## 2.30 – 01.01.2027
### Neu
- „Freigaben …“ im Menü: alle Erlaubnisse mit Stand, Zweck und Knopf an einer Stelle
### Behoben
- Spektrum: klare Meldung, wenn Spotify auf diesem Mac keinen Ton ausgibt, statt auf die Erlaubnis zu verweisen

## 2.20 – 01.01.2027
### Neu
- Spotify: Spektrum der laufenden Musik als Standardansicht; Listen erst nach Antippen eines Bereichs

## 2.10 – 01.01.2027
### Neu
- Spotify: „Zuletzt“ mit den zuletzt gehörten Alben; Listen nach dem letzten Hören geordnet
- ▶ an jedem Album, Künstler und jeder Playlist
### Besser
- Titelbilder und Zwischenüberschriften: Alben und Titel sind klar getrennt
### Behoben
- Die Liste lässt sich mit dem Finger schieben

## 2.03 – 01.01.2027
### Besser
- Programme: Werkzeuge nennen die App, die sie gestartet hat

## 2.02 – 01.01.2027
### Besser
- Spotify: kurze Listen nutzen die volle Höhe, lange werden vollständig geladen

## 2.01 – 01.01.2027
### Behoben
- Bei Regen bleibt der Tagesverlauf sichtbar; der Regen steht jetzt neben der Temperatur

## 2.00 – 01.01.2027
### Neu
- Wetter: Regenzeile aus dem Radar, sobald in den nächsten zwei Stunden Regen kommt

## 1.91 – 01.01.2027
### Besser
- Die Backup-Kachel heißt „DEVONthink-Backup“ und gehört zum neuen Modul „DEVONthink“
- Während der Sicherung Prozent und Balken, sobald das Backup-Programm den Fortschritt meldet

## 1.90 – 01.01.2027
### Neu
- Abfahrten mit Zielort: Verbindungen mit Ankunft und Anschlüssen
- Abfahrtszeit als Uhrzeit zuschaltbar

## 1.82 – 01.01.2027
### Besser
- Beim Bearbeiten stehen alle Knöpfe oben statt am unteren Rand

## 1.81 – 01.01.2027
### Neu
- Time Machine blinkt ebenso, wenn eines der Ziele zu lange nicht gesichert wurde

## 1.80 – 01.01.2027
### Neu
- Backup-Status blinkt rot, wenn die letzte Sicherung zu lange zurückliegt (Tage einstellbar, Vorgabe 14)

## 1.70 – 01.01.2027
### Neu
- Time Machine: Sicherung je Ziel starten und abbrechen, Fortschritt, alte Stände durchsuchen
- „Mac-Menüleiste verdecken“: das Fenster füllt den Bildschirm und behält seine Titelleiste
- Version und „Was ist neu“ im Menü der Menüleiste
### Besser
- Aufgeräumtes Release Log

## 1.60 – 01.01.2027
### Neu
- Spotify-Kachel mit Cover, Zurück, Play/Pause und Vor; Halten und Ziehen regelt die Lautstärke
- Bereiche der Spotify-Bibliothek wählbar, Suche mit Bildschirmtastatur in der Kachel

## 1.50 – 01.01.2027
### Neu
- Abfahrten von Bus und Bahn
- Spotify-Bibliothek: Playlists, Alben, Künstler, Suche und Warteschlange
- Backup-Status für DTBackup und andere Programme
- Quellcode offen (MIT-Lizenz)
### Besser
- Lautstärke kompakter, nicht regelbare Geräte ausblendbar

## 1.40 – 01.01.2027
### Neu
- Timer und Stoppuhr, Countdown
- Zwischenablage, Programme, Time Machine, Downloads
- Regenradar, Luftqualität und Pollen
- Module auf allen Seiten zeigen
### Besser
- Einstellungen in Unterseiten, „+ Neu“ nach Gruppen
- „Seite importieren“ als eigener Punkt
- Die Taste „Entfernen“ löscht das gewählte Modul

## 1.30 – 31.12.2026
### Neu
- Seiten für die ganze Fläche mit eigenen Modulen und Tasten, wechseln per Wischen, Punktleiste oder Taste
- Neue Seiten leer, als Kopie, aus SQ Mischen, Vorlagen, Layouts oder Sicherungen

## 1.20 – 31.12.2026
### Neu
- Über 15.000 Symbole für Tasten mit Gliederung, deutscher Suche und Farbwahl
- Vollbild ohne Titel- und Menüleiste, mit kleinen Zeichen oben rechts

## 1.10 – 31.12.2026
### Neu
- Wetter Stunde für Stunde: Temperatur, Sonne, Regen, Wind und Böen
### Behoben
- Kein Absturz mehr beim erneuten Öffnen während des Starts

## 1.00 – 31.12.2026
### Neu
- Erste Version 1.00
- Durchsuchbare Hilfe in der App, direkte Wege zu Frage, Fehlermeldung und Wunsch

## Vor 1.00 – Dezember 2026
### Neu
- Touch-Bedienung mit mehreren Fingern, Format „hochkant“
- Einrichtung beim ersten Start, Module zum Ein- und Ausschalten
- Layout „Standard“ für jeden Mac
