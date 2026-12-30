# AlexFit für iPhone: Konzept

Stand: 30.12.2026 · **freigegeben**, es gelten die Vorschläge aus Abschnitt 10 · Phasen 2 bis 8 fertig. Installation, Erneuern und Testliste stehen in [IPHONE.md](IPHONE.md)

**Rechenkern testen:** `swift test` im Ordner `AlexFitCore`. Ändert sich die Web-App, schlägt `fixturesMatchCurrentWebApp` an. Dann die Vergleichsdaten neu erzeugen, Aufruf siehe Kopf von `Tools/generate-fixtures.cjs`, `Tools/generate-backup-fixtures.cjs`, `Tools/generate-workout-fixtures.cjs` und `Tools/generate-progress-fixtures.cjs`.

**App testen:** `AlexFit.xcodeproj` in Xcode öffnen, Schema `AlexFit`, dann Cmd+U. «Daten» ist in «Heute» oben rechts erreichbar.

Vorlage ist die Web-App auf `main`, Commit `63fa4d5`, Version 2026.12.11.29. Wo README und Code sich widersprechen, gilt der Code. Beispiel: Die README nennt drei Phasen, der Code hat vier, darunter eine Deload-Woche.

## 1. Ziel

Eine eigene iPhone-App in SwiftUI. Sie rechnet wie die Web-App, fühlt sich aber an wie eine Apple-App. Alle Daten bleiben auf dem iPhone. Kein Konto, kein Server.

`main` und die Web-App bleiben unverändert. Alles Neue liegt auf `ios/swift` im Ordner `ios-swift`.

## 2. Funktionen: was kommt mit?

### Heute

| Web-App | iPhone-App |
|---|---|
| Heutige Einheit mit Start, Fortsetzen oder «erledigt» | Ja |
| Wochenziel und Planserie | Ja |
| Ruhetage unterbrechen die Serie nicht | Ja |
| Zwei Skips pro Monat | Ja, siehe Frage 3 |
| Krank oder Ferien: Serie pausieren; Krankheitstage verlängern die Phase | Ja |
| Hinweis auf nächste Phase, Wechsel bleibt manuell | Ja |
| Hinweis auf fälliges Backup (nach 30 Tagen) | Ja |
| Erholung erfassen (Schlaf, Energie, Stress) | Ja |
| Nacken-Check und Beschwerden | Ja, gleiche Regeln und Texte |

### Krafttraining

| Web-App | iPhone-App |
|---|---|
| 12-Wochen-Plan, vier Krafttage und Cardio-Samstag | Ja |
| Wochenplan, Verschieben, Samstag als Reserve | Ja |
| Aktueller Satz im Mittelpunkt | Ja |
| Gewicht aus den Hantelstufen, Wiederholungen, Sekunden, RPE | Ja |
| Vorbelegung aus derselben letzten Einheit | Ja |
| Letzten Satz übernehmen, Satz ergänzen oder entfernen | Ja |
| Übung tauschen, ergänzen, entfernen | Ja |
| Pausentimer pro Übung | Ja |
| Technikvideos | Ja, siehe Frage 5 |
| Muskelgrafik | Ja, siehe Frage 4 |
| Teiltraining speichern, Zusammenfassung, Bestwerte | Ja |
| Eigene Vorlagen und geänderter Standardplan | Ja |
| Dropsätze bei Liegestützen | Nur alte Einträge anzeigen |

### Cardio

| Web-App | iPhone-App |
|---|---|
| Freies Training und Intervalle mit Ring | Ja |
| Pause, Fortsetzen, Überspringen, Beenden | Ja |
| Gehen, Joggen, Radfahren, Rudern, HIIT | Ja |
| Aktivität nachtragen, bearbeiten, löschen | Ja |
| Tempo, Pace, Pace pro 500 m | Ja, nur wenn die Distanz erfasst ist |
| Pauschale Kalorien, z. B. 70 kcal pro km | Nein, das sind keine Messwerte |

### Fortschritt und Einstellungen

| Web-App | iPhone-App |
|---|---|
| Verlauf, Kalender, Suche, Detailansicht | Ja |
| Gewicht, Bauchumfang, Körperfett, Kraft | Ja, mit Swift Charts |
| Wochenrückblick und Fortschrittscheck | Ja |
| Fortschrittsfotos | Ja, siehe Frage 3 |
| Bericht für den Coach | Ja, über «Teilen» |
| Hantelstufen und Übungssperren | Ja |
| Hell und Dunkel | Ja, folgt dem iPhone |

### Was wegfällt

| Web-App | Grund |
|---|---|
| Gym-Programm und Geräteauswahl | In der Web-App archiviert |
| Ernährung, Rezepte, Kochplan, Einkauf | Aus der Web-Navigation entfernt; Ernährung läuft in Yazio |
| Kalorien- und Proteinrechner | In der Web-App nur noch Archiv |
| Web-Push und Cloudflare-Dienst | Ersetzt durch Funktionen des iPhones |
| Kalenderdatei (.ics) | Ersetzt durch Mitteilungen |
| CSV und Apple-Health-XML | Ersetzt durch JSON-Sicherung und Apple Health |
| Updateprüfung, Installationshinweis, Offline-Cache | Bei einer iPhone-App unnötig |

Daten aus weggelassenen Bereichen gehen nicht verloren. Der Import bewahrt sie auf, der Export gibt sie wieder aus.

## 3. Rechenregeln

Diese Regeln kommen in ein eigenes Swift-Paket `AlexFitCore` ohne Oberfläche.

**Plan und Phasen**

| Phase | Wochen | Sätze Hauptübung / übrige | Reserve (Wdh.) |
|---|---|---|---|
| 1 Wiedereinstieg | 2 | 2 / 2 | ca. 3 |
| 2 Aufbau | 4 | 3 / 2 | 2–3 |
| 3 Deload | 1 | 2 / 1 | 4–5 |
| 4 Festigen | 5 | 3 / 2 | 2 |

- Mo Oberkörper A, Di Unterkörper A, Mi Oberkörper B, Fr Unterkörper B, Sa Cardio nach Wahl.
- Der Phasenwechsel bleibt manuell. Ab Phase 2 ersetzt Suitcase Carry den Seitstütz.
- Im Deload schlägt die Web-App kein leichteres Gewicht vor. Sie zeigt nur den Hinweis «gleich oder etwa 10 % leichter». Das bleibt so.

**Steigerung:** Die App schlägt die nächste Hantelstufe nur vor, wenn alles zutrifft:

1. zwei vollständige Einheiten der Übung, Teiltrainings zählen nicht
2. alle geplanten Sätze mit gleichem Gewicht am oberen Wiederholungsziel
3. RPE überall erfasst und höchstens 8
4. keine Sperre und keine Beschwerden in den letzten 14 Tagen
5. nächste Stufe höchstens rund 10 % schwerer (Grenze im Code: Faktor 1,101)

**Hantelstufen:** 2,5 · 3,5 · 4,5 · 5,5 · 6,5 · 8 · 9 · 10 · 11,5 · 13,5 · 16 · 18 · 20,5 · 22,5 · 24 kg. Andere Gewichte aus alten Einträgen bleiben unverändert.

> **Auffällig:** Mit diesen Stufen erfüllen nur zwei Schritte die 10-%-Regel: 20,5 → 22,5 und 22,5 → 24 kg. Darunter schlägt die Web-App nie eine Steigerung vor, sondern rät zu mehr Wiederholungen oder einem Zwischengewicht. Siehe Frage 2.

**Sperren und Beschwerden**

- Voreingestellt gesperrt: Farmer's Walk, Pike Push-ups, Dumbbell Shrugs. Beim Import gelten deine eigenen Sperren.
- Beschwerden über 0 bei einer Übung sperren diese Übung.
- Gemeldete neurologische Symptome halten das Training an. Die nächste allgemeine Meldung ohne solche Symptome hebt das wieder auf.
- Die Texte der Web-App werden wörtlich übernommen. Die App gibt keine eigenen medizinischen Ratschläge.

**Verschieben**

- Eine Einheit oder diese und alle folgenden. Nur in die Zukunft.
- Belegte Tage und Tage mit Training werden nie überschrieben. Bei einem Konflikt ändert sich gar nichts.
- Der Cardio-Samstag wandert bei «alle folgenden» mit. Zusätzliche Bike-Einträge bleiben stehen.

**Ausserdem im Paket:** Vorbelegung, Wochenziel, Serie, Skips, Krankheitstage, Bestwerte, geschätztes Maximum, Volumen, Gewichtstrend, Fortschrittscheck, Intervallablauf.

### Vergleich mit der Web-App

- `coach-core.js` und `training-plans.js` laufen direkt im Swift-Test, über Apples JavaScriptCore. Swift und JavaScript erhalten dieselben erfundenen Eingaben und müssen dasselbe liefern.
- Verschieben, Vorbelegung, Serie und Bestwerte stecken im Code der Web-Oberfläche. Dafür startet ein Skript die echte Web-App mit deren vorhandener Testumgebung und speichert die Ergebnisse als Vergleichsdatei.
- Geprüft werden auch Grenzfälle: Monats- und Jahreswechsel, Sommerzeit, Rundung, leere Werte.
- Die Vergleichsdaten enthalten Prüfsummen der verwendeten Web-Dateien. Ändert sich die Web-App später, schlägt ein Test an.

**Bewusste Abweichungen**

- Fehlen bei einem gespeicherten Satz die Wiederholungen ganz, wertet die Web-App das Ziel als erreicht. AlexFitCore tut das nicht und schlägt dann kein höheres Gewicht vor. Das betrifft nur veränderte Sicherungen.
- Beim Hinzufügen einer Sicherung lässt die Web-App unbekannte Felder weg. Die iPhone-App behält sie. Alte deutsche Übungsnamen übersetzt sie sofort, die Web-App nur bei «Alles ersetzen».
- Die Kalenderwoche fehlt im Paket. Die Web-App braucht sie nur für Rezepte. Dort ist sie 2027 ab dem 4. Januar um eins zu hoch.

## 4. Aufbau

```text
ios-swift/
  KONZEPT.md
  AlexFit.xcodeproj
  AlexFitCore/        Swift-Paket: Rechenregeln und Tests
  App/                Oberfläche, Speicher, Import, Health, Mitteilungen
  Widgets/            Widget und Live-Aktivität
  Shared/             gemeinsame Typen von App und Widget
  AppTests/  AppUITests/
```

- Swift 6, SwiftUI, SwiftData, Swift Charts, ab iOS 26. Keine fremden Bibliotheken.
- Das Paket kennt weder SwiftUI noch SwiftData. So bleibt es schnell testbar.
- Deine Apple-Team-Nummer steht in einer lokalen Datei, die Git ignoriert.
- Ein neuer GitHub-Workflow ist nicht geplant.

### Speicher

Der ganze Stand hat dieselbe Form wie eine Sicherung der Web-App. So geht beim Import und Export kein Feld verloren. SwiftData speichert ihn in zwei Tabellen:

| Tabelle | Inhalt |
|---|---|
| `StoredRecord` | je ein Datensatz pro Training, Cardio, Gewicht, Erholung, Foto und Vorlage |
| `StoredValue` | je ein Datensatz für Einstellungen, Plan und Beschwerden, laufendes Training, Zusätze der iPhone-App und unbekannte Bereiche |

- **Ein Weg für Änderungen:** Alles läuft über `DataStore.update`. Geschrieben wird nur, was sich geändert hat, und zwar sofort. Bei einem Fehler bleibt der alte Stand.
- **Beschädigter Speicher:** Lässt er sich nicht öffnen, zeigt die App das an und überschreibt nichts.
- **Laufende Einheit:** Jede Änderung wird sofort gespeichert, nicht erst am Ende.
- **Timer:** Gespeichert wird der Endzeitpunkt, nicht die Restzeit. So stimmt die Zeit auch nach Sperre oder Neustart.
- **Tage:** Ein Trainingstag bleibt ein reines Datum. So verschiebt ihn keine Zeitzone.
- **Widget:** Es erhält über eine App-Gruppe nur eine kleine Übersicht für heute, nicht die ganze Datenbank.

### Import und Sicherung

1. Datei auswählen.
2. Prüfen: Format, Datumswerte, Gewichte, Übungen, Cardio-Arten. Bei Fehlern wird nichts gespeichert, und die App nennt die Stelle.
3. Vorschau: Anzahl neu, doppelt und unvollständig, pro Bereich. Doppelt heisst: schon auf dem iPhone oder mehrfach in der Datei.
4. Wählen: **Hinzufügen** oder **Alles ersetzen**.
5. Vor dem Import legt die App automatisch eine Sicherung an. «Rückgängig» stellt genau diesen Stand wieder her. Hast du seither etwas geändert, warnt die App vorher.

Doppelte Einträge erkennt die App wie die Web-App: Training an der Kennung oder an Datum und Name, Gewicht am Datum, Cardio an Datum, Art und Dauer.

Der Export nutzt das Backup-Format 2 der Web-App. Zusätze der iPhone-App stehen in einem eigenen Bereich. Ein Test prüft, dass Import und Export nichts verlieren.

## 5. Bildschirme

Vier Tabs: **Heute** (Blau, `sun.max`), **Krafttraining** (Violett, `dumbbell`), **Cardio** (Türkis, `figure.run`), **Fortschritt** (Orange, `chart.line.uptrend.xyaxis`). Einstellungen liegen oben rechts in «Heute».

| Tab | Startbildschirm | Weitere Ansichten |
|---|---|---|
| Heute | heutige Einheit mit grosser Starttaste, Woche, Serie | Wochenplan, Verschieben, Erholung, Beschwerden, Einstellungen |
| Krafttraining | Trainingstage und Phase | Vorschau, laufendes Training, Abschluss, Vorlagen |
| Cardio | Art und Form wählen, Start | Ringtimer, Auswertung, Nachtragen, Verlauf |
| Fortschritt | wichtigste Kurven | Kraft, Körper, Wochenrückblick, Kalender, Verlauf, Fotos |

### Laufendes Training

```text
 Oberkörper A                    18:42   Beenden

 Bankdrücken                          Video  Muskeln
 Satz 2 von 3 · Ziel 8–12

        16 kg                    10
      pro Hantel           Wiederholungen
      [ − ] [ + ]            [ − ] [ + ]

 RPE   5  6  7  8  9  10
 Letztes Mal: 16 kg × 9

 [            Satz abschliessen            ]
```

- Während der Pause steht dort gross die Restzeit, mit «+30 s» und «Weiter».
- Die wichtigsten Tasten liegen unten, erreichbar mit dem Daumen.
- Darunter steht, was als Nächstes kommt. Der ganze Ablauf öffnet sich als Blatt; dort lassen sich Übungen ergänzen und entfernen.
- Das Training läuft im Vollbild. Verkleinert bleibt es über der Tableiste sichtbar.

### Gestaltung

- Liquid Glass kommt von den Standardbausteinen: Tableiste, Werkzeugleiste, Blätter, Tasten. Zahlen, Listen und Diagramme stehen auf ruhigen Flächen ohne Glas.
- Richtung nach dem Redesign vom 29.12.2026: umrandete Karten, schmale, fette Titel, kleine Überschriften in Grossbuchstaben, Farbstreifen pro Trainingstag, Grün für erledigt, Gold für Rekorde. Dunkel fast schwarz, hell bleibt möglich.
- SF Pro (Titel in der schmalen Variante) und SF Symbols; Tabfarbe als Akzent.
- Nicht übernommen: Umschalter Home/Gym (Gym ist archiviert), Serie in Wochen (die Web-App zählt Tage), fester Name und Lob ohne Grundlage.
- Die Haupttasten im Training stehen auf einer deckenden Leiste, damit kein Text durchscheint.
- Farbe ist nie das einzige Zeichen. Wichtige Tasten sind mindestens 60 Punkte hoch.
- Grosse Schrift, VoiceOver, «Bewegung reduzieren» und «Transparenz reduzieren» prüfe ich für jeden Bildschirm.

## 6. Apple Health (Phase 6)

| Lesen | Schreiben |
|---|---|
| Gewicht, Körperfett, Puls, Ruhepuls, Schlaf, Schritte, aktive Energie, Trainings | Krafttraining, Cardio, Gewicht, Körperfett |

- Jede Erlaubnis kommt erst bei der passenden Funktion. Ohne Erlaubnis läuft alles andere weiter.
- **Keine Doppelten:** Jeder Eintrag erhält eine feste Kennung mit Versionsnummer. Apple ersetzt damit den alten Eintrag, statt einen zweiten anzulegen.
- Überschneidet sich ein Training zeitlich mit einem fremden Eintrag, zum Beispiel von der Uhr, fragt die App vor dem Schreiben.
- Geändert und gelöscht werden nur Einträge von AlexFit.
- **Alte Einträge ohne Uhrzeit** kommen nicht in Apple Health. Die Uhrzeit wäre erfunden.
- Apple sagt der App nicht, ob du das Lesen abgelehnt hast. Sie zeigt darum «Keine Daten verfügbar» und nennt den Weg zu den Einstellungen.
- Bei gesperrtem iPhone sind Health-Daten meist nicht lesbar.

**So ist es umgesetzt:**

- Alles steht unter «Heute» → «Mehr» → «Apple Health». Jeder Schalter fragt nur seine eigene Erlaubnis.
- Gesichert wird ab dem Einschalten. Ältere Trainings lassen sich im Trainingsverlauf einzeln sichern.
- Beginn, Ende und Pausen merkt sich die iPhone-App im Zusatzfeld `ios` eines Eintrags. Die Web-App ignoriert es.
- Nicht gesichert werden nachgetragenes Cardio, nachgetragenes Gewicht, Einheiten mit unbekannten Pausen und Einträge, deren Datum oder Dauer später geändert wurde. Die App nennt den Grund.
- Kalorien schreibt AlexFit nicht, sie wären geschätzt.
- Gewicht und Cardio anderer Apps übernimmst du von Hand. Eigene Werte werden nie ersetzt, Übernommenes geht nicht zurück an Apple Health.
- Ein Import oder dessen Rücknahme löscht nichts in Apple Health.
- Die Distanz wird auf die Abschnitte ohne Pause verteilt. Sonst zieht Apple Health den Anteil der Pause ab.
- Jede Abfrage nennt auch die früher erlaubten Funktionen. Sonst verwirft Apple Health eine schon erteilte Schreiberlaubnis.
- Was gesichert ist, merkt sich `Health.json` auf dem iPhone. Die Datei gehört nicht zur Sicherung.
- Ohne Leseerlaubnis für Trainings kann die App Überschneidungen nicht erkennen.
- Seit iOS 27 lässt sich das Lesen auf die letzten 30 Tage begrenzen. Ältere Werte fehlen dann beim Übernehmen.

## 7. Mitteilungen und iPhone-Funktionen (Phase 7)

Alles ist unter «Heute», Menü oben rechts, «Mitteilungen» einstellbar. Am Anfang ist nur die Live-Aktivität an. Jede Erlaubnis fragt AlexFit erst beim Einschalten der Funktion ab.

| Funktion | Umsetzung |
|---|---|
| Trainingserinnerung | Lokale Mitteilung, Uhrzeit pro Wochentag. Nur für geplante, noch offene Einheiten, 21 Tage im Voraus |
| Ende der Satzpause | Aus, Mitteilung oder Wecker (AlarmKit). In der offenen App vibriert es nur |
| Intervallwechsel | Lokale Mitteilungen, beim Start geplant, höchstens 42. Das Ende ist immer dabei |
| Live-Aktivität | Übung, Satz, Restzeit, Tasten «Satz erledigt», «+30 s», «Weiter», bei Cardio «Pause» |
| Intervalle gesperrt umschalten | Trainingssitzung über HealthKit hält die App aktiv. Braucht die Schreiberlaubnis von Apple Health |
| Widget | Heutige Einheit klein, mit den zwei nächsten Tagen mittel |
| Siri und Kurzbefehle | «Starte mein Training mit AlexFit», «Trage mein Gewicht in AlexFit ein» |

- **21 Tage:** iOS nimmt höchstens 64 geplante Mitteilungen pro App an. Wer AlexFit drei Wochen lang nicht öffnet, bekommt danach keine Erinnerung mehr.
- **Normale Mitteilungen** bleiben bei Stummschaltung stumm, und ein Fokus kann sie zurückhalten. «Zeitkritische» Mitteilungen brauchen das bezahlte Konto. Für die Satzpause gibt es darum den Wecker.
- Ist der Wecker nicht erlaubt, kommt für die Satzpause eine normale Mitteilung.
- Ein klingelnder Wecker verstummt nicht, wenn AlexFit im Hintergrund die Pause aufräumt. Er endet mit «Stopp» oder beim Öffnen von AlexFit.
- Die Live-Aktivität wechselt am Ende der Satzpause ohne laufende App. Bei Intervallen zeigt sie danach die Zeit bis zum Schluss, ausser «Intervalle gesperrt umschalten» ist an.
- **Aufbau:** `SignalCenter` leitet aus den Daten den gewünschten Stand ab und gibt nur Änderungen an iOS weiter. App und Widget teilen eine kleine Datei in der App-Gruppe mit den Titeln der nächsten Tage, keine Körper- oder Trainingswerte.
- Beim ersten Start der Trainingssitzung öffnete iOS im Simulator einmal die Einstellungen. Sie läuft auch in der Pause weiter, weil sich vom Sperrbildschirm aus keine neue zuverlässig starten lässt.
- **Gewicht über Siri** ist eine Zahl in kg ohne Einheit, sonst schlägt «Kurzbefehle» Gramm vor. Steht für heute schon ein Gewicht, fragt AlexFit vor dem Ersetzen.
- **Eigene Kennung:** `APP_ID` in `Config/Local.xcconfig` ändert App, Widget und App-Gruppe zusammen.

## 8. Kostenlose Apple-ID

Geprüft am 29.12.2026 in Apples Dokumentation, siehe Quellen. Vor Phase 6 nochmals geprüft: Apple Health geht mit dem kostenlosen Konto. Vor Phase 7 erneut geprüft: Nichts davon braucht das bezahlte Konto. Am 30.12.2026 mit dem kostenlosen Konto signiert und auf dem iPhone installiert, samt HealthKit, App-Gruppe und Widget. Ob Wecker und Kurzbefehle dort funktionieren, zeigt die Testliste.

| Funktion | Kostenlos? |
|---|---|
| HealthKit | Ja |
| App-Gruppen (für das Widget) | Ja |
| Hintergrundmodi | Ja |
| Lokale Mitteilungen, Live-Aktivität, Widget | In der Tabelle steht keine Einschränkung |
| AlarmKit | Nicht in der Tabelle; Apple verlangt einen Erlaubnistext. Test auf dem iPhone nötig |
| Siri über App Intents | Voraussichtlich ja; Test nötig. Die ältere Siri-Berechtigung ist kostenpflichtig |
| Push über einen Server | Nein, wird nicht gebraucht |
| Zeitkritische Mitteilungen | Nein |

**Grenzen des kostenlosen Kontos:** Die Installation läuft nach 7 Tagen ab und muss dann vom Mac erneuert werden. Erlaubt sind 3 Apps pro Gerät und 10 App-Kennungen. AlexFit braucht zwei Kennungen, eine für die App und eine für das Widget.

Beim Erneuern die App nicht löschen, sonst sind die Daten weg. Vorher immer sichern.

## 9. Phasen

| Phase | Ergebnis |
|---|---|
| 1 | Dieses Konzept |
| 2 | Rechenkern, Vergleichstests mit der Web-App |
| 3 | Speicher, Import mit Vorschau und Rückgängig, Sicherung |
| 4a | «Heute» und laufendes Training als Bildschirmfotos, **danach warte ich auf dein OK** |
| 4b | übriges Krafttraining, Wochenplan, Beschwerden |
| 5 | Cardio und Fortschritt |
| 6 | Apple Health |
| 7 | Mitteilungen, Live-Aktivität, Widget, Siri |
| 8 | Installation auf dem iPhone, Testliste |
| später | Apple Watch |

Nach jeder Phase: bauen, alle Tests, im Simulator durchklicken, Bildschirmfotos prüfen, Fehler beheben, committen, pushen, kurz berichten.

**Apple Watch (eigene Phase, noch nicht geplant im Detail):** Satz abschliessen am Handgelenk, Pausentimer mit Vibration, Puls während des Trainings. Der Rechenkern ist dafür wiederverwendbar.

### Was der Simulator nicht zeigen kann

Vibration, Stummschalter und Fokus, Alarme am echten Sperrbildschirm, deine Health-Daten, Installation und Ablauf nach 7 Tagen, Bedienung mit einer Hand. Dafür bekommst du nach jeder Phase eine kurze Testliste.

### Risiken

| Risiko | Umgang |
|---|---|
| Regeln weichen von der Web-App ab | Direkter Vergleich mit dem JavaScript |
| Import beschädigt Daten | Prüfung, Vorschau, automatische Sicherung, Rückgängig |
| Echte Daten gelangen ins öffentliche Repo | Nur erfundene Testdaten; Backups werden von Git ignoriert |
| Intervallwechsel bei gesperrtem iPhone unzuverlässig | Test auf dem Gerät, bevor ich mich festlege |

### Abweichungen von der Web-App (Phase 4b)

- «Krank» und «Ferien» frieren den echten Stand der Serie ein. Die Web-App setzt dabei immer 0.
- Eine Vorlage speichert die tatsächliche Zahl der Sätze. Wird sie gelöscht, gilt für den Tag wieder der Plan der Phase.
- «Flexible Reserve» lehnt auch Tage ab, die der Standardplan belegt.
- Mindestens eine Übung bleibt immer im Training.

### Abweichungen von der Web-App (Phase 5)

- Kalorien und Muskelanteil lassen sich nicht erfassen. Alte Werte bleiben in den Daten erhalten.
- Ein zweites Gewicht am selben Tag ersetzt das erste, mit Hinweis davor.
- Der Kalender zeigt vergangene Tage ohne Training als «Kein Eintrag», nicht als verpasst.
- Fotos werden auf etwa 800 Pixel verkleinert. Eine Obergrenze für die Anzahl gibt es nicht.
- Der Bericht ist lesbarer Text zum Teilen.
- Die Frage nach dem Neustart steht als eigene Ansicht im Tab «Cardio». Ein Hinweisfenster ging unter, wenn gleichzeitig ein Krafttraining lief.

## 10. Offene Fragen

Wenn du nur «OK» sagst, gelten die Vorschläge.

1. **Timer nach Neustart:** Die Web-App stellt laufende Uhren pausiert wieder her. Du willst an derselben Stelle weitermachen. *Vorschlag: Pausentimer und Uhr laufen nach der echten Zeit weiter. Eine laufende Cardio-Einheit fragt «Fortsetzen oder beenden?».*
2. **10-%-Regel:** Soll sie trotz deiner Hantelstufen bleiben? *Vorschlag: Ja, genau wie die Web-App. Eine Änderung machen wir später bewusst in beiden Apps.*
3. **Fotos und Skips:** In deiner Liste fehlen sie, in der Web-App gibt es sie. *Vorschlag: Beides übernehmen.*
4. **Muskelgrafik:** Die Web-App nutzt Umrisse aus «Body Muscles» (Apache-2.0). Es sind nur Zeichendaten, kein Programmcode. *Vorschlag: Übernehmen, mit Lizenzhinweis in den Einstellungen.*
5. **Videos:** Sie liegen auf YouTube. *Vorschlag: In YouTube oder Safari öffnen, nicht einbetten.*
6. **Node.js:** Einen Teil der Vergleichsdaten muss die echte Web-App erzeugen, dafür braucht es Node.js. Auf deinem Mac ist es nicht installiert, eine geprüfte Kopie liegt im temporären Ordner der letzten Sitzung. *Vorschlag: Diese Kopie nutzen, nichts installieren.*

## Quellen

- [Apple: Funktionen nach Kontotyp](https://developer.apple.com/help/account/reference/supported-capabilities-ios)
- [Apple: Entwicklerkonto und Grenzen ohne Mitgliedschaft](https://developer.apple.com/support/compare-memberships/)
- [Apple: Alarme mit AlarmKit](https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit)
- [Apple: Live-Aktivitäten](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
- [Apple: Zugriff auf Health-Daten](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)
- [Apple: Kennung gegen doppelte Health-Einträge](https://developer.apple.com/documentation/healthkit/hkmetadatakeysyncidentifier)
- [Apple: Trainingssitzung](https://developer.apple.com/documentation/healthkit/hkworkoutsession)
