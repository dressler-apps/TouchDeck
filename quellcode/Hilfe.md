## Erste Schritte {#start}
TouchDeck ist ein Dashboard mit Tastenfeld: links Kacheln mit Werten, rechts Tasten, die Programme starten oder Aktionen auslösen.

- **Bearbeiten** (oben rechts) ändert die Anordnung und die Tasten.
- **Menü** (oben rechts oder das Symbol in der Menüleiste) wechselt das Layout und öffnet die Einstellungen.
- Neue Installationen beginnen mit dem Layout „Standard“: Prozessor, Arbeitsspeicher, Netzwerk, Speicher, Wetter und zwölf Tasten für Programme, die jeder Mac mitbringt. Wer TouchDeck schon länger nutzt, fügt es unter **Einstellungen → Bibliothek und Layouts** hinzu.

## Einrichtung und Bildschirm {#einrichtung}
Beim ersten Start öffnet sich die Einrichtung. Alles, was dort steht, findest Du später unter **Menü → Einstellungen**.

- **Bildschirm:** TouchDeck öffnet auf dem gewählten Bildschirm, auch wenn er erst nach dem Start bereit ist. Im Format „hochkant“ füllt das Fenster ihn aus.
- **Wetter:** Ort und Anzahl der Vorhersagetage. Zunächst ist die Stadt Deiner Zeitzone eingetragen.
- **Beim Anmelden starten** und **Immer im Vordergrund** findest Du unter „Allgemein“.
- **Plugins:** Unter **Einstellungen → Plugins** schaltest Du jedes Plugin ein oder aus; aufgeklappt richtest Du es ein; eigene lassen sich dort hinzufügen und entfernen. Alle liegen im Ordner `~/Library/Application Support/TouchDeck/Plugins` („Mitgeliefert“ und „Eigene“). Jedes Plugin hat eine Version; eine erlaubte eigene mit höherer Version ersetzt die mitgelieferte (wirkt nach einem Neustart). Ein Plugin läuft mit allen Rechten von TouchDeck, deshalb nur Vertrautes laden. Vorlage für eigene: Ordner `Beispiele/Hallo` im Quellcode.

**Ersatz bei Ausfall:** Bei Kacheln, die ohne Verbindung nichts tun können (Mischpult, Home Assistant, Synology, FRITZ!Box, Spotify, Claude, Abfahrten, Wetter), wählst Du beim Bearbeiten: stehen lassen, Platz freigeben oder ein anderes Modul an ihrer Stelle. Gewechselt wird erst, wenn der Ausfall eine Weile anhält (meist ein bis zwei Minuten, bei Mischpult und Home Assistant nach wenigen Sekunden); ist die Verbindung wieder da, kommt die ursprüngliche Kachel zurück.
- **An den Bildschirmrand heften** (Menü oder Einstellungen → Allgemein): Das Deck verschwindet am linken, rechten, oberen oder unteren Rand, nur eine kleine Lasche bleibt. Mit der Maus darauf (oder per Tipp) fährt es herein und verschwindet wieder, sobald die Maus es verlässt. Beim Bearbeiten bleibt es offen. Bei verdeckter Menüleiste ruht die Funktion.
- **Mac-Menüleiste verdecken** (Menü oder Einstellungen → Allgemein): Das Fenster füllt den Bildschirm samt Menüleiste, sieht sonst aus wie immer. Auch Einblendungen von Menüleisten-Verwaltern wie Barbee liegen dann dahinter.

## Touch-Bedienung {#touch}
Wähle unter **Einstellungen → Bildschirm** den Touch-Monitor. TouchDeck liest den Touchscreen dann selbst und legt Berührungen auf diesen Bildschirm, solange es läuft.

Dafür braucht TouchDeck zwei Berechtigungen von macOS: **Eingabeüberwachung** und **Bedienungshilfen**. Fehlt eine, zeigt der Abschnitt „Bildschirm“ sie mit einem Knopf zum Öffnen. Danach TouchDeck neu starten.

**Der Schalter steht auf „an“, aber es geht nicht:** Dann ist der Eintrag veraltet. Wähle „Berechtigungen zurücksetzen und neu starten“ und erteile beide Berechtigungen neu.

Erprobt ist die Touch-Bedienung mit einem 10″-Display mit WingCool-Touch („T16PB“), dort auch mit mehreren Fingern. Andere USB-Touchscreens werden erkannt, sind aber noch nicht an echten Geräten geprüft.

## Bearbeiten {#bearbeiten}
Die Einstellungen der App (oben links „App“) sind in Seiten gegliedert: Bildschirm, Allgemein, Wetter, Plugins, Bibliothek und Layouts, Sicherung. **+ Neu** zeigt zuerst Tasten, Alltag, Mac sowie Wetter und draußen, darunter unter „Plugins“ die Kacheln je eingeschaltetem Plugin.

Im Bearbeiten-Modus sind alle Geräte gesperrt, es wird nichts geschaltet.

- **Antippen** wählt einen Baustein oder eine Taste; rechts (hochkant: links) erscheinen die Einstellungen.
- **Ziehen** verschiebt, der Griff unten rechts ändert die Größe.
- **+ Neu** fügt eine Kachel hinzu. Die Pfeile nehmen Schritte zurück.
- Die Taste **Entfernen** (oder Rücktaste) löscht die gewählte Kachel, bei gewählter Taste deren Belegung. Rückgängig holt es zurück.
- **Fertig** übernimmt, **Verwerfen** stellt den Stand vor dem Bearbeiten wieder her.

## Tasten {#tasten}
Im Bearbeiten-Modus eine Taste antippen und eine Art wählen: Programm, Datei oder Ordner, Webseite, Tastenkürzel, Text, Medien, Layout wechseln, Tastenordner, Seiten oder eine Sequenz aus mehreren Schritten.

- Tasten lassen sich kopieren und in der **Bibliothek** speichern.
- Ordner enthalten oben links die Taste „Zurück“.
- Für Medientasten, Kürzel und Text fragt macOS nach den Bedienungshilfen.

**Symbole:** Unter „Aussehen → Symbol wählen“ stehen über 15.000 Zeichen bereit: SF Symbols, Material Design Icons und Markenlogos. Sie sind gegliedert (Smart Home, Medien, Technik, Büro …), die Suche versteht deutsche und englische Wörter, und die Farbe wählst Du je Taste. Bei Home-Assistant-Tasten lässt sich das dort vergebene Symbol übernehmen. „Eigenes Bild wählen“ nimmt weiterhin eine Bilddatei.

## Seiten {#seiten}
Ein Layout kann mehrere Seiten haben. Jede Seite ist die ganze Fläche mit eigenen Kacheln und eigenen Tasten, etwa vorn das Dashboard und dahinter das Mischpult.

- **Wechseln:** waagrecht wischen (Finger oder Maus), die Punktleiste unten antippen oder eine Taste „Seite vor“ bzw. „Seite zurück“ belegen. Auf Fadern, Reglern und Schaltern wechselt Wischen die Seite nicht; dort nimmst Du die Leiste.
- **Neue Seite** (beim Bearbeiten unter „+ Neu“ oder ohne Auswahl unter „Seiten“): leer, Kopie dieser Seite oder SQ Mischen.
- **Seite importieren** (an denselben Stellen): aus einem anderen Layout, einer Vorlage oder einer Sicherungsdatei. Hat die Quelle mehrere Seiten, wählst Du aus, welche.
- Dort lassen sich Seiten auch umsortieren und löschen.
- **Für alle Seiten:** beim Bearbeiten eine Kachel wählen und „Auf allen Seiten zeigen“ einschalten. Sie steht dann überall an derselben Stelle; ein solches Tastenfeld hat auch überall dieselben Tasten.
- Frühere Tastenseiten sind jetzt ganze Seiten mit denselben Kacheln. Die alte Einrichtung bleibt als `config-v3.json` neben der neuen liegen.

## Layouts und Sicherung {#layouts}
Mehrere Anordnungen nebeneinander, jede mit eigenen Tasten. Wechseln über das Menü oder eine Taste.

- Beim Bearbeiten ohne Auswahl: Name, Format (8:3, 16:9, 16:10, frei, hochkant), neues Layout, Vorlagen.
- **Einstellungen → Sicherung** schreibt alles in eine Datei. Zugangsdaten stehen nicht darin; Texttasten stehen im Klartext darin.

Das Format **hochkant** passt ein Layout an ein gedrehtes Display an: Die Kacheln bleiben oben, Tasten und Fader rücken darunter.

## Kacheln {#kacheln}
Prozessor, Grafik, Arbeitsspeicher, Stromaufnahme, Lüfter, Netzwerk und Laufwerke; Wetter mit Vorhersage, Sonnenverlauf und Mondphase; Uhr, Kalender und Termine, Akku und Ton.

Am MacBook bietet die Kachel **Messwert** auch den eingebauten Akku an: Ladestand, ob er lädt oder entlädt, Ladeleistung, Stromverbrauch aus dem Akku und Batteriegesundheit.

## Timer und Countdown {#timer}
**Timer:** Zeit mit 5, 10, 25 oder ±1 Minute wählen, dann ▶. Am Ende läutet er eine halbe Minute und blinkt, bis Du ihn antippst. Er läuft auch auf anderen Seiten weiter, aber nicht über das Beenden von TouchDeck hinaus. Das Zeichen oben rechts wechselt zur Stoppuhr. Beim Bearbeiten lässt sich **Pomodoro** wählen.

**Countdown:** Beim Bearbeiten den Zieltag wählen, auf Wunsch jedes Jahr.

## Mac-Kacheln {#mac}
- **Lautstärke:** Antippen eines Namens wählt das Gerät. Beim Bearbeiten lässt sich „Nur regelbare Geräte zeigen“ einschalten.
- **Zwischenablage:** die letzten 20 kopierten Texte; Antippen kopiert erneut, dann wie gewohnt einfügen. Nichts wird gespeichert, als vertraulich markierte Passwörter fehlen. Fragt macOS nach dem Zugriff auf die Zwischenablage, erlaube ihn.
- **Programme:** die größten Verbraucher nach CPU oder RAM. Gedrückt halten beendet eine App nach Rückfrage. Werkzeuge, die eine App gestartet hat, nennen sie in Klammern, etwa „ditto (DTBackupManager)“.
- **Time Machine:** alle Ziele mit letzter Sicherung (ab drei Tagen rot), ▶ sichert auf dieses Ziel, ■ bricht nach Rückfrage ab. Dazu „Durchsuchen“ und „Einstellungen“. Liegt bei einem Ziel die letzte Sicherung länger als 14 Tage zurück, **blinkt die Kachel rot** (Tage beim Bearbeiten unter „Warnung“, 0 = nie).
- **Downloads:** die neuesten Dateien; Antippen öffnet, gedrückt halten zeigt sie im Finder.

## Quellcode {#quellcode}
TouchDeck ist quelloffen (MIT-Lizenz): [github.com/dressler-apps/TouchDeck](https://github.com/dressler-apps/TouchDeck).

## Abfahrten {#abfahrten}
Beim Bearbeiten die Haltestelle suchen. Die Kachel zeigt die nächsten Abfahrten, mit Verspätung, soweit der Verkehrsbetrieb sie meldet.

Mit einem **Zielort** (Haltestelle, Ort oder Adresse) zeigt sie stattdessen Verbindungen dorthin: Abfahrt, Ankunft und die Anschlusslinien. **Uhrzeit zeigen** stellt neben die Restzeit die Abfahrtszeit.

Daten: [transitous.org/sources](https://transitous.org/sources/), © OpenStreetMap.

## Spotify-Kachel {#spotify}
Ersetzt die Spotify-Tasten: Cover des laufenden Titels, Zurück, Play/Pause und Vor. Die Lautstärke stellst Du mit dem Balken darunter: **ziehen** oder **Leiser/Lauter** antippen. Spielt ein anderes Gerät (z. B. eine Alexa), wird dessen Lautstärke geregelt; dafür musst Du angemeldet sein. Der Player braucht nur die Spotify-App auf dem Mac.

**Bibliothek** (Playlists, Alben, Künstler, Als Nächstes, Suche, Geräte): beim Bearbeiten wählst Du, welche Bereiche erscheinen. Dafür braucht es Spotify Premium und einmal die Anmeldung unter **App → Plugins → Spotify**: im Developer Dashboard von Spotify eine eigene App anlegen, die dort genannte Redirect URI eintragen, die Client-ID in TouchDeck übernehmen und anmelden.

Unter **App → Plugins → Spotify** lässt sich einstellen, dass Spotify beim Anmelden und beim Start von TouchDeck ausgeblendet wird; die Musik läuft weiter.

Während Musik läuft, steht links groß das Cover mit Titel, Fortschritt und Tasten, rechts die **Titel des Albums**: Der laufende ist markiert, Antippen springt zu einem anderen. Aus einer Playlist oder einem Künstler heraus steht dort **Als Nächstes**, bei einem einzelnen Titel stattdessen große Pegel. Beim Bearbeiten der Kachel stellst Du ein: was rechts steht, Größe des Covers (auch als Hintergrund), Pegelbalken (hinter der ganzen Kachel, groß hinter der Liste, Streifen unten oder aus), Schriftgröße der Liste sowie Lautstärke und Gerät.

Läuft Musik **auf diesem Mac**, zeigt die Kachel rechts ein **Spektrum**, darüber Titel, Album und Fortschritt (dafür ist die Anmeldung unten nötig). Spielt Spotify auf einem anderen Gerät (Alexa, Lautsprecher, Handy), stehen auch dort Gerät, Titel, Album, Fortschritt und die nächsten Titel über den Balken; die sind dann nur **nachempfunden**: Sie bewegen sich mit Wiedergabe und Pause, aber nicht zum Klang, weil der nicht über den Mac läuft. Steht das Gerät im selben Raum, schaltet **Mithören** echte Pegel aus dem Mikrofon ein; ein Tipp auf den Mikrofonnamen wechselt das Mikrofon. Es läuft nur, solange die Anzeige zu sehen ist, gespeichert wird nichts. Dabei schlagen auch Gespräche aus, und macOS zeigt seinen Mikrofon-Punkt in der Menüleiste. Eine Liste erscheint nach Antippen eines Bereichs; das Wellen-Zeichen, ein zweites Antippen oder zwei Minuten Ruhe führen zurück. Beim ersten Mal fragt macOS nach dem Zugriff auf Systemaudio: TouchDeck liest nur den Ton von Spotify und speichert nichts.

Unter **Geräte** (oder mit einem Tipp auf „Spielt auf …“) legst Du fest, wo die Musik spielt: dieser Mac, Lautsprecher, Alexa oder Handy, wie unter „Connect“ in Spotify. Es erscheint, was Spotify gerade meldet. Fehlt ein Lautsprecher, benutze ihn einmal kurz und öffne den Bereich erneut.

**Alben**, **Künstler** und **Playlists** zeigen das zuletzt Gehörte zuerst, darunter das Gespeicherte. Die Liste schiebst Du mit dem Finger, **Zurück** bringt Dich an dieselbe Stelle. Antippen öffnet die Seite eines Künstlers, Albums oder einer Playlist, **▶** spielt alles davon. Auf der Künstlerseite wechselst Du zwischen Alben, Singles und Compilations, von einem Album kommst Du mit **Künstler ›** dorthin. Bei einem Titel spielt Antippen. Als gehört gilt ein Album, wenn es als Album lief oder mindestens drei Titel daraus. Listen werden kurz aufgehoben; **↻** lädt sie neu.

Je Kachel stellst Du beim Bearbeiten ein, welche Bereiche in welcher Reihenfolge erscheinen, womit die Kachel öffnet, wie sortiert wird (zuletzt gehört, wie in Spotify, Name, Interpret), ob Liste oder Raster mit großen Covern, wie groß die Schrift ist, was nach dem Abspielen passiert und wann es ohne Bedienung zurückgeht.

**Warteschlange:** Mit **+** an einem Titel oder Album stellst Du Dir zusammen, was laufen soll. Im Bereich **Warteschlange** startest Du sie, sortierst mit den Pfeilen, entfernst mit **✕** oder leerst alles. Sie ist eine private Playlist „TouchDeck Warteschlange“ in Deinem Spotify-Konto, spielt deshalb auf jedem Gerät weiter, auch ohne TouchDeck, und steht auch auf dem Handy. Gespieltes bleibt stehen; in den Kacheleinstellungen lässt es sich automatisch entfernen (solange die Kachel die laufende Musik zeigt). Wer TouchDeck schon vorher angemeldet hatte, meldet sich dafür einmal neu an. Langes Drücken auf einen Titel hängt ihn weiterhin an Spotifys eigene Warteschlange.

Die **Suche** filtert nach Künstlern, Alben, Titeln oder Playlists, lädt auf Wunsch mehr Treffer und merkt sich die letzten Suchwörter. Sie hat eine eigene Bildschirmtastatur; auch die normale Tastatur geht.

## Nachrichten und WhatsApp

Eine Kachel mit den neuesten Chats aus **Nachrichten** und **WhatsApp**, nach Zeit sortiert, mit Zahl der ungelesenen. Antippen zeigt den Text für 15 Sekunden, ein zweites Antippen öffnet den Chat. Nötig ist der **Festplattenvollzugriff** (Einstellungen → Berechtigungen); TouchDeck darf damit alle Dateien lesen, liest für diese Kachel aber nur die beiden Chat-Datenbanken, speichert und verschickt nichts. Mit der Erlaubnis für **Kontakte** stehen Namen statt Nummern. WhatsApp hat dafür keine offizielle Schnittstelle; nach einem Update kann die Anzeige dort ausfallen.

## Bedienen mit der Maus

Listen in den Kacheln lassen sich mit dem Rad (oder Wischen nach oben und unten) scrollen, Regler damit verstellen. Wischen nach links oder rechts, auch mit einem kippbaren Rad, wechselt die Seite.

## Einzeltaste

Unter **+ Neu** gibt es die **Einzeltaste**: eine Taste als eigener Baustein, frei platzierbar und in jeder Größe. Beim Bearbeiten antippen und wie eine Taste im Feld belegen (außer Ordner). Über **Kopieren** und **Einfügen** wandert eine vorhandene Taste aus dem Feld auf eine Einzeltaste.

## SQ-Tasten frei belegen

Eine SQ-Taste kann **Sel** (wählt den Kanal, dem Kanalzug und SQ-Kachel folgen) oder **Mix (Sends on Fader)** sein; beides lässt sich bei SQ-Tasten und SQ-Kacheln auch auf Antippen, Doppeltipp oder Halten legen. Kanalzüge und Faderbank bekommen auf Wunsch eigene Tasten **Sel** und **Sends on Fader**. Bei **SoftKeys** und **FX-Wähltasten** lässt sich jede Taste einzeln auswählen, ordnen und beschriften.

## SQ-Mix & Layer

Die Tasten **LR, Aux und FX** arbeiten wie die Mix-Tasten am Pult (Sends on Fader): Die Fader in TouchDeck zeigen dann die Sends auf diesen Mix; ein zweiter Tipp führt zurück zu LR. Am Pult selbst wird dabei nichts umgeschaltet.

Die Tasten **Layer A–F** zeigen in der Faderbank den Layer, wie er am Pult belegt ist; ein zweiter Tipp führt zurück zur eigenen Belegung. Auf Wunsch folgt auch die Meterbridge, schalten die Tasten die Ebene am Pult mit oder übernehmen die Ebenenwahl vom Pult.

Beim Bearbeiten lässt sich jede Taste einzeln belegen, ordnen und beschriften.

## Antippen öffnet die passende App

Kacheln ohne eigene Tasten öffnen beim Antippen, was zu ihnen gehört: Messwerte und Programme die Aktivitätsanzeige, Speicher das Festplattendienstprogramm, Wetter, Regenradar und Pollen WetterOnline, Kalender, Termine und Countdown den Kalender, Uhr und Timer die Uhr, Home-Assistant-Werte Home Assistant, Claude die Claude-App, die Backups DTBackup bzw. die NAS, Akku, Ton und Time Machine die passende Systemeinstellung, Abfahrten bahn.de, Downloads den Ordner. Schalter und Tasten in einer Kachel behalten ihre Aufgabe. Beim Bearbeiten lässt sich je Kachel unter **Beim Antippen** etwas anderes oder nichts wählen.

## Synology NAS

Zeigt die Aufgaben von **Hyper Backup** mit Ergebnis, letzter und nächster Sicherung und Fortschritt, dazu die Belegung der Volumes und Warnungen zu den Platten. Fehlgeschlagene oder seit 14 Tagen (einstellbar) überfällige Backups lassen die Kachel rot blinken. Verbinden unter **App → Plugins → Synology** mit einem Administratorkonto, bei zweistufiger Anmeldung einmal mit Code. Bei einem selbst ausgestellten Zertifikat merkt sich TouchDeck das der ersten Verbindung.

## FRITZ!Box {#fritzbox}
Zeigt, ob die Internetverbindung steht und seit wann, dazu Download und Upload mit Auslastung, den Verlauf der letzten fünf Minuten und die Datenmenge laut Zähler der Box. Die Raten sind Mittelwerte über etwa fünf Sekunden. Antippen öffnet die Oberfläche der FRITZ!Box. TouchDeck liest nur und verstellt nichts.

Die Einstellungen erscheinen, wenn Du beim Bearbeiten die Kachel antippst; sie gelten für alle FRITZ!Box-Kacheln und wirken sofort. Dort trägst Du den **Tarif** ein, auf den sich die Auslastung bezieht. Ohne Angabe gilt, was die Technik der Leitung hergibt; das ist oft mehr als gebucht.

**Anmeldung (freiwillig):** Mit einem Benutzer der FRITZ!Box zeigt die Kachel auch, wie lange die Box läuft, und die Version von FRITZ!OS. Das Passwort liegt unverschlüsselt auf diesem Mac in einer Datei, die nur Dein Benutzerkonto lesen darf.

- **Führt nicht ins Heimnetz:** statt „fritz.box“ die IP-Adresse der Box eintragen, meist 192.168.178.1. TouchDeck fragt nur private Adressen ab.
- **Gibt keine Auskunft:** in der FRITZ!Box unter „Heimnetz → Netzwerk → Netzwerkeinstellungen“ den Zugriff für Anwendungen und die Statusinformationen über UPnP erlauben.

## DEVONthink-Backup {#backup}
Zeigt das Ergebnis der letzten Sicherung von DTBackup. Andere Programme können dieselbe Kachel nutzen, wenn sie eine JSON-Datei schreiben mit `name`, `zustand` (`laeuft`, `ok`, `warnung`, `fehler`), `beginn`, `letzterErfolg` (beide ISO 8601), `meldung`, `gueltigTage` und während des Laufs `fortschritt` (0 bis 1); dann zeigt die Kachel Prozent und Balken. Mit der Liste `datenbanken` (je `name`, `anteil` 0 bis 1 und `schritt`: `wartet`, `pruefen`, `archivieren`, `export`, `fertig`, `fehler`, `uebersprungen`; DTBackup ab 1.80) zeigt sie zusätzlich, wie viele Datenbanken gesichert sind, einen Balken mit einem Abschnitt je Datenbank und den Stand jeder einzelnen. Die Kachel gehört zum Plugin „DEVONthink“ und steht unter „+ Neu“ als „DEVONthink-Backup“.

Liegt die letzte erfolgreiche Sicherung länger als 14 Tage zurück, **blinkt die Kachel rot**. Die Zahl der Tage stellst Du beim Bearbeiten unter „Warnung“ ein, 0 schaltet das Blinken ab.

## Regenradar, Luft und Pollen {#draussen}
Beide gelten für den Wetterort. Auch das **Wetter** zeigt das Radar, aber nur wenn Regen kommt: neben der Temperatur „Regen ab 11:40“ mit kleinen Balken. Das **Regenradar** zeigt als Balken den Niederschlag der nächsten zwei Stunden (Radar des DWD, nur Deutschland und Umgebung). **Luft und Pollen** zeigt den europäischen Luftqualitätsindex (kleiner ist besser) und, in Europa, den Pollenflug. Es sind Modellwerte, keine Messung vor Deiner Tür.

## Wetter und Drohnenwetter {#wetter}
Ort und Vorhersagetage gelten für alle Wetterkacheln.

**Tagesverlauf:** Unter den Tagen steht Stunde für Stunde, wie das Wetter wird: Lage, Temperatur, Sonnenschein (gelber Balken, ab einer Viertelstunde auch eine Sonne im Symbol), Regenrisiko und -menge, Wind und Böen in km/h. Ohne Auswahl ist es der heutige Tag; tippe auf einen anderen Tag, um dessen Verlauf zu sehen. Nach zwei Minuten zeigt die Kachel wieder heute. Vergangene Stunden sind abgeblendet, die laufende ist hervorgehoben. Mit dem Plugin Drohnenwetter zeigt ein Strich unter jeder Stunde die Flugampel. In schmalen Kacheln fasst eine Spalte zwei oder drei Stunden zusammen; in sehr kleinen entfällt der Verlauf. Jede Wetterkachel lässt sich beim Bearbeiten auf **Allgemeines Wetter** stellen.

Ort, Vorschau und Grenzwerte stehen unter **Einstellungen → Plugins → Wetter und Flugampel**. Ist dort **Drohnenwetter** eingeschaltet, zeigen die übrigen Wetterkacheln Flugampel, Kp-Wert und goldene Stunde. Die Ampel ist nur ein Wetterhinweis, keine Luftraumprüfung.

## Plugins {#plugins}
Unter **Einstellungen → Plugins** schaltest Du jedes Plugin ein oder aus, von Wetter und Kalender über Timer und Time Machine bis Home Assistant, Mischpult und Spotify. Ein ausgeschaltetes Plugin erscheint in keiner Auswahl, baut keine Verbindung auf und fragt keine Berechtigungen ab. Vorhandene Kacheln und Tasten bleiben erhalten.

## Home Assistant {#homeassistant}
Plugin einschalten, Adresse eintragen und mit Benutzername und Passwort anmelden, bei Bedarf mit Zwei-Faktor-Code. Das Passwort wird nicht gespeichert, nur das Anmelde-Token. Alternativ geht ein langlebiges Zugriffstoken.

Das Token liegt in einer eigenen Datei der App, die nur Dein Benutzerkonto lesen darf. Bei einer Adresse mit http:// gehen die Anmeldedaten unverschlüsselt durchs Netzwerk.

Licht, Steckdosen, Schalter, Ventilatoren, Szenen, Skripte und Knöpfe lassen sich schalten, alles andere wird nur angezeigt.

- **Token abgelehnt** oder **Anmeldung abgelaufen:** neu anmelden.
- **keine Verbindung:** Adresse und Netzwerk prüfen.

### Auto (Volvo)

Die Kachel **Auto (Volvo)** zeigt Ladestand und Reichweite, ob geladen wird, ob das Auto verriegelt ist, offene Türen und Klappen, Warnungen und den Kilometerstand. Darunter liegen Tasten zum Verriegeln, Entriegeln (mit Rückfrage) und für die Klima; sie lassen sich beim Bearbeiten ausblenden. Was Dein Auto nicht meldet, fehlt in der Kachel.

Voraussetzung ist die Integration **Volvo** in Home Assistant. Sie braucht einen kostenlosen API-Schlüssel von developer.volvocars.com; die Anleitung steht unter home-assistant.io/integrations/volvo. Ist sie eingerichtet, findet TouchDeck das Auto von selbst.

## Mischpult Allen & Heath SQ {#sq}
Plugin einschalten und die IP-Adresse des Pults eintragen oder **Im Netz suchen**. Eine Anmeldung ist nicht nötig.

Fader mit Pegelanzeige, Mutes, Szenen, SoftKeys, EQ und Player. Befehle werden nur an Pulte mit Firmware 1.6.3 bis 1.6.5 gesendet (Player-Befehle nicht an 1.6.5).

## Claude-Verbrauch {#claude}
Zeigt die Auslastung eines Claude-Abos. Dazu liest TouchDeck, nur wenn die Kachel verwendet wird, das Anmelde-Token von Claude Code aus dem Schlüsselbund und fragt damit api.anthropic.com ab.

## Berechtigungen {#rechte}
**Einstellungen → Berechtigungen** zeigt alle Erlaubnisse, die Deine eingeschalteten Funktionen brauchen, mit ihrem Stand. „Erlauben“ bzw. „Prüfen“ fragt macOS oder öffnet die passende Liste. Fehlt etwas, steht **Berechtigungen** mit der Zahl auch direkt im Menü; ist die Touch-Bedienung blockiert, öffnet sich das Fenster beim Start von selbst. Wirkt ein Eintrag trotz Schalter nicht, hilft „Alle zurücksetzen und neu fragen“.

Je nach Funktion fragt macOS nach: Bedienungshilfen (Tastenkürzel, Text, Medientasten, Touch), Eingabeüberwachung (Touch), Automation (Spotify), Kalender (nur lesend) und lokales Netzwerk.

## Updates und Support {#updates}
TouchDeck sucht beim Start und alle sechs Stunden nach Updates. Wurde nur ein Plugin geändert, erneuert TouchDeck nur dieses; es gilt nach einem Neustart. Lehnst Du eine Version ab, wird sie nicht erneut angeboten; installieren kannst Du sie über **Menü → Nach Updates suchen**.

Fragen, Fehler und Wünsche: die Knöpfe unten in diesem Fenster.
