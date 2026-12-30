# AlexFit für die Apple Watch: Konzept

Stand: 30.12.2026 · **Vorschlag, noch nichts gebaut** · Gehört zu [KONZEPT.md](KONZEPT.md)

## 1. Ziel

Das iPhone bleibt während des Trainings in der Tasche. Am Handgelenk siehst du den aktuellen Satz, hakst ihn ab und spürst das Ende der Pause.

Die Watch-App ist eine Ergänzung. Planen, Auswerten und Sichern bleiben auf dem iPhone, und AlexFit läuft auch ohne Watch vollständig.

## 2. Was die Watch kann

### Dabei

| Funktion | Auf der Watch |
|---|---|
| Heute | Geplantes Training mit «Starten», oder Ruhetag |
| Aktueller Satz | Übung, Satz 2 von 4, Gewicht, Wiederholungen oder Sekunden |
| Werte ändern | Feld antippen, Krone drehen. Gewicht springt in deinen Hantelstufen |
| Satz abschliessen | Grosse Taste unten, auf neueren Modellen auch Doppeltippen mit Daumen und Zeigefinger |
| Pause | Restzeit als Ring, Vibration am Ende, «+30 s» und «Weiter» |
| Übungen | Liste zum Wechseln der Übung, gesperrte sind markiert |
| Cardio | Frei oder Intervalle, Vibration bei jedem Wechsel, Pause, Beenden |
| Puls | Live während des Trainings. Fehlt die Messung, steht dort «–» |
| Zifferblatt | Komplikation mit dem heutigen Training |

### Bewusst nicht dabei

Übungen tauschen oder hinzufügen, Vorlagen, Wochenplan, Beschwerden erfassen, Fortschritt, Fotos, Sicherung. Das ist auf dem kleinen Bildschirm mühsam und auf dem iPhone schon gelöst.

Beschwerden und Sperren gelten wie in der Web-App: Eine gesperrte Übung lässt sich auch auf der Watch nicht abhaken.

## 3. Bedienung

Drei Seiten während des Trainings, seitlich wischen:

1. **Steuerung:** Pause, Beenden
2. **Satz:** Startseite. Oben Übung und Satz, in der Mitte die Werte, unten «Satz erledigt». In der Pause ersetzt der Ring mit der Restzeit die Werte
3. **Übungen:** Liste mit Fortschritt

- Farben wie auf dem iPhone: Violett für Kraft, Türkis für Cardio.
- Bei gesenktem Handgelenk bleiben Restzeit und Satz gedimmt sichtbar.
- Grosse Schrift, VoiceOver und reduzierte Bewegung werden geprüft.
- Beenden fragt nach. Die Zusammenfassung mit Notiz bleibt auf dem iPhone.

## 4. Abgleich zwischen iPhone und Watch

Das ist der heikelste Teil. Es gilt: **Das iPhone führt die Daten, die Watch schickt Änderungen.**

1. Das iPhone schickt den Stand des laufenden Trainings an die Watch.
2. Die Watch zeigt eine Änderung sofort an, speichert sie bei sich und schickt sie ans iPhone.
3. Das iPhone rechnet sie mit dem gleichen Rechenkern ein und schickt den neuen Stand zurück.

| Fall | Verhalten |
|---|---|
| iPhone ausser Reichweite | Watch macht weiter und reicht die Änderungen später nach |
| Änderung kommt zweimal an | Jede hat eine eigene Kennung und zählt nur einmal |
| Derselbe Satz auf beiden Geräten geändert | Die spätere Änderung gilt, pro Satz |
| Übung inzwischen auf dem iPhone getauscht | Der Satz wird nicht der neuen Übung zugeschrieben. AlexFit fragt nach |
| Training auf dem iPhone schon beendet | Nachzügler verändern es nicht still. AlexFit fragt nach |
| Watch-App stürzt ab oder Akku leer | Übertragene Sätze sind auf dem iPhone, die übrigen kommen beim nächsten Öffnen der Watch-App |

**Starten** braucht in der ersten Fassung das iPhone in Reichweite, auch gesperrt in der Tasche. **Weitermachen** geht ohne. So können nicht zwei Trainings gleichzeitig entstehen.

**Technik:** WatchConnectivity von Apple. `sendMessage` für sofort, `transferUserInfo` als Warteschlange für jede Änderung, `updateApplicationContext` für den neuesten Stand. Kein Server.

**Was auf der Watch liegt:** nur das heutige und das laufende Training sowie noch nicht übertragene Änderungen. Kein Verlauf, keine Körperdaten, keine Fotos. Deine Vorgabe «alle Daten bleiben auf dem iPhone» wird damit um diese Kopie erweitert, siehe Frage 2.

## 5. Apple Health ohne doppelte Einträge

Für Puls und Vibration bei gesenktem Handgelenk startet die Watch eine Trainingssitzung von Apple. Daraus folgt:

- **Nur ein Eintrag:** Ein Training wird entweder von der Watch oder vom iPhone gesichert, nie von beiden. Die Watch gibt dem Eintrag dieselbe Kennung wie AlexFit auf dem iPhone, und das iPhone prüft vor dem Schreiben darauf.
- **Nur eine Sitzung:** Auf der Watch läuft immer nur eine. Startest du AlexFit, während die Trainings-App von Apple aufzeichnet, endet jene Aufzeichnung. AlexFit weist vor dem ersten Start darauf hin. Umgekehrt beendet ein Start dort die Sitzung von AlexFit. Deine Sätze bleiben erhalten, es fehlt nur der Puls.
- **Ohne Erlaubnis** funktioniert das Abhaken trotzdem, ohne Puls. Ob die Watch dann bei gesenktem Handgelenk am Pausenende vibriert, muss der Test zeigen.
- Die Sitzung, die das iPhone heute für gesperrte Intervalle nutzt, bleibt aus, wenn die Watch führt.

**Noch zu prüfen:** ob das iPhone einen von der Watch gesicherten Eintrag später ändern oder löschen darf. Wenn nicht, sichert nur das iPhone und die Watch verwirft ihren Eintrag.

## 6. Mitteilungen

Führt die Watch das Training, vibriert nur sie. Wecker und Mitteilung für die Satzpause bleiben auf dem iPhone dann aus, damit nicht beide melden. Meldet sich die Watch nicht mehr, übernimmt das iPhone wieder.

## 7. Kostenlose Apple-ID

Geprüft am 30.12.2026.

| Punkt | Stand |
|---|---|
| App-Gruppen und Hintergrundmodi auf der Watch | Gehen laut Apple unabhängig vom Konto |
| Apple Health auf der Watch | Für das iPhone kostenlos und schon signiert. Für die Watch nicht eindeutig lesbar, Test nötig |
| App-Kennungen | Höchstens 10. Die Watch-App braucht 1 weitere, die Komplikation noch 1 |
| Geräte | Höchstens 3. Ob die Watch eines belegt, sagt Apple nicht |
| 3 Apps pro Gerät | **Unklar, ob die Watch-App mitzählt.** Mit SideStore, Takt und AlexFit sind auf dem iPhone alle drei Plätze belegt |
| Ablauf | Nach 7 Tagen, wie auf dem iPhone. Erneuert wird beides zusammen |

Zu den drei Plätzen: In Apples Forum berichtet jemand mit kostenlosem Konto, dass die erste Watch-App lief und die zweite sich nicht installieren liess. Der gelesene Auszug nennt keinen Grund. Das klärt nur ein Versuch.

## 8. Was schon da ist

- Der Rechenkern `AlexFitCore` lässt sich für watchOS bauen, nur mit einer kleinen Ergänzung in `Package.swift`. Probeweise ausserhalb des Projekts gebaut, ohne Fehler und Warnungen. Die Tests liefen dort noch nicht.
- Das laufende Training rechnet mit echter Uhrzeit und lässt sich speichern und wieder laden. Beides braucht der Abgleich.
- Xcode und der Watch-Simulator sind installiert. Es braucht keine fremden Bibliotheken.

Neu sind die Watch-App, der Abgleich mit eigenen Tests und die Aufteilung bei Apple Health.

## 9. Schritte

| Schritt | Ergebnis | Weiter nur, wenn |
|---|---|---|
| W1 | **Versuch:** fast leere Watch-App auf deiner Watch, mit Apple Health und einer Nachricht ans iPhone | Installation und Signatur gehen kostenlos |
| W2 | Abgleich im Rechenkern, mit Tests für alle Fälle aus Abschnitt 4 | Alle Tests bestehen |
| W3 | Krafttraining: Satz, Krone, Pause, Übungsliste. Zuerst Bildschirmfotos | Du gibst die Gestaltung frei |
| W4 | Trainingssitzung, Puls, genau ein Eintrag in Apple Health | Kein doppelter Eintrag auf deinen Geräten |
| W5 | Cardio mit Intervallen, Komplikation | |
| W6 | Ganze Testliste auf Watch und iPhone | |

W1 kommt zuerst, weil dort alles scheitern kann. Vorher eine Sicherung in AlexFit erstellen und auf der Watch den Entwicklermodus einschalten.

Vor W2 sollte die [Testliste fürs iPhone](IPHONE.md) erledigt sein, denn die Watch baut darauf auf.

## 10. Was der Simulator nicht zeigen kann

Vibration, echter Puls, Doppeltippen, Verhalten bei gesenktem Handgelenk, Akku, Verbindungsabbrüche und Installation mit kostenlosem Konto. Apple rät, die Übertragung nur mit echten Geräten zu testen. Bei der Watch bist du also öfter gefragt als beim iPhone.

## 11. Risiken

| Risiko | Umgang |
|---|---|
| Kein Platz für eine vierte App | W1 zeigt es. Dann entscheidest du: eine andere App entfernen, bezahltes Konto oder keine Watch-App |
| Sätze gehen verloren oder zählen doppelt | Jede Änderung wird gespeichert, bis das iPhone sie bestätigt; Tests für jeden Fall |
| Doppelte Trainings in Apple Health | Gleiche Kennung, Prüfung vor dem Schreiben, eigener Schritt W4 |
| Trainingssitzung braucht Akku | Messung auf deiner Watch |

## 12. Offene Fragen

Bei 2 bis 5 gilt der Vorschlag, wenn du nur «OK» sagst.

1. **Welche Watch hast du, und welche watchOS-Version?** Zu finden auf der Watch unter Einstellungen › Allgemein › Info. Geplant ist ab watchOS 26. Vom Modell hängt auch das Doppeltippen ab.
2. **Kopie auf der Watch:** Darf das heutige und laufende Training dort liegen? *Vorschlag: Ja, sonst geht es ohne Verbindung nicht weiter.*
3. **Start ohne iPhone:** *Vorschlag: In der ersten Fassung nein, Weitermachen ja.*
4. **Trainings-App von Apple:** Soll AlexFit deren Aufzeichnung ersetzen? *Vorschlag: Ja, wenn du auf der Watch in AlexFit startest.*
5. **Komplikation:** *Vorschlag: Ja, aber erst in W5. Sie braucht eine weitere App-Kennung.*

## Quellen

- [Apple: Funktionen auf der Watch nach Kontotyp](https://developer.apple.com/help/account/reference/supported-capabilities-watchos/)
- [Apple: Grenzen ohne Mitgliedschaft](https://developer.apple.com/support/compare-memberships/)
- [Apple-Forum: Watch-App mit kostenlosem Konto](https://developer.apple.com/forums/thread/658196) (nur als Auszug gelesen)
- [Apple: Trainingssitzung auf der Watch](https://developer.apple.com/documentation/healthkit/running-workout-sessions)
- [Apple: HKWorkoutSession](https://developer.apple.com/documentation/healthkit/hkworkoutsession)
- [Apple: WatchConnectivity](https://developer.apple.com/documentation/watchconnectivity/wcsession)
- [Apple: Doppeltippen](https://developer.apple.com/documentation/swiftui/view/handgestureshortcut(_:isenabled:))
- [Apple: Entwicklermodus](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
