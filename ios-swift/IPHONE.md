# AlexFit auf dem iPhone

## Installieren und erneuern

Mit der kostenlosen Apple-ID gilt eine Installation 7 Tage. Danach öffnet sich AlexFit nicht mehr, die Daten bleiben aber auf dem iPhone. Nach dem Erneuern sind sie wieder da.

1. In AlexFit eine Sicherung erstellen: «Heute», Menü oben rechts, «Daten und Sicherung». Nicht im Projektordner ablegen.
2. iPhone entsperren und mit dem Mac verbinden, per Kabel oder im gleichen WLAN.
3. `AlexFit.xcodeproj` in Xcode öffnen, oben dein iPhone wählen, dann Cmd+R.

**AlexFit nie löschen, um sie neu zu installieren.** Dabei gehen alle Daten auf dem iPhone verloren.

- **«Nicht vertrauenswürdiger Entwickler»:** Einstellungen › Allgemein › VPN und Geräteverwaltung › deine Apple-ID › Vertrauen.
- **Höchstens 3 Apps:** Mehr selbst signierte Apps erlaubt das kostenlose Konto nicht gleichzeitig auf einem iPhone.
- **Neuer Mac:** `ios-swift/Local.xcconfig` anlegen, mit der Zeile `DEVELOPMENT_TEAM = ` und deiner Team-Nummer. Die Datei bleibt ausserhalb von Git.
- **`APP_ID` nicht mehr ändern.** Eine andere Kennung wäre für das iPhone eine neue, leere App.

## Testliste

### 1. Start und Daten
- [ ] AlexFit öffnet sich.
- [ ] Sicherung aus der Web-App über «Sicherung importieren» laden. Stimmt die Vorschau?
- [ ] Serie, letzte Trainings, Gewicht und Trainingsplan mit der Web-App vergleichen.
- [ ] Danach in AlexFit eine eigene Sicherung erstellen.

### 2. Krafttraining
- [ ] Ein Training starten, einen Satz abschliessen. Vibriert es am Ende der Pause?
- [ ] AlexFit im App-Umschalter schliessen und wieder öffnen. Geht es an derselben Stelle weiter?
- [ ] Lässt sich alles mit einer Hand bedienen?

### 3. Mitteilungen
- [ ] Wecker für die Satzpause einschalten. Fragt iOS nach der Erlaubnis?
- [ ] Klingelt er gesperrt? Bei Stummschaltung? Mit Fokus?
- [ ] Klingelt er sichtbar, wenn eine andere App offen ist? Der Simulator zeigte ihn dort nicht.
- [ ] Erinnerung auf in ein paar Minuten stellen, an einem Tag mit offenem Training. Kommt sie?

### 4. Sperrbildschirm und Widget
- [ ] Live-Aktivität: «Satz erledigt», «+30 s» und «Weiter» gesperrt antippen.
- [ ] Intervalle bei gesperrtem iPhone: Kommt jeder Wechsel?
- [ ] «Intervalle gesperrt umschalten» einschalten. Wechselt die Anzeige mit? Wie viel Akku kostet eine Einheit?
- [ ] Widget klein und mittel hinzufügen. Zeigt es das heutige Training?

### 5. Siri
- [ ] «Starte mein Training mit AlexFit»
- [ ] «Trage mein Gewicht in AlexFit ein»

### 6. Apple Health
- [ ] Erst nach der Sicherung einschalten. Fragt iOS nur nach dem, was du einschaltest?
- [ ] Ein kurzes Training speichern. Steht es genau einmal in Apple Health?
- [ ] Mit Apple Watch: Fragt AlexFit bei einem Training zur selben Zeit nach?

### 7. Nach 7 Tagen
- [ ] AlexFit erneuern. Sind alle Daten noch da?

Fehler bitte mit Bildschirmfoto notieren, aber nicht ins öffentliche Repository legen.
