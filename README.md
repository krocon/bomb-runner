# Bomb Runner (Classic Dynablaster / Bomberman)

Ein Retro-Arcade-Spiel in **Godot 4**, inspiriert vom Charme des klassischen **Dynablaster / Bomberman (1990/1991)** – mit 16-Bit-Pixel-Art, selbst synthetisierter Chiptune-Musik & Retro-SFX, CRT-Scanlines, Singleplayer-Arcade-Modus, lokalem Battle-Modus und **Netzwerk-Multiplayer (LAN & Online)**.

---

## Features

- **Authentischer Dynablaster-Charme**
  - Klassisches 15×13-Spielfeld mit unzerstörbaren Pfeilern, weichen Ziegelblöcken mit Bröckel-Animation, Bodenschatten und 3 wählbaren Arena-Themes (*Classic Green*, *Stone Castle*, *Magma Foundry*).
  - **Corner-Sliding-Bewegung** (sanftes Um-die-Ecke-Gleiten an Pfeilern wie im Original).
  - **Kettenreaktionen** zwischen Bomben, **Bomb Kick**, **Shield**, **Full Fire** und der berüchtigte übertragbare **Totenkopf-Fluch (Skull)**!
  - **HURRY UP! Sudden Death**: Bei 40 Sekunden Restzeit stürzen unzerstörbare Stahlblöcke spiralförmig nach innen.
  - Optionale **CRT-Scanlines** (`F2`) sowie selbst komponierte **Chiptune-BGM & 16-Bit-SFX** (`M` für Mute).

- **3 Spielmodi**
  1. **1P Arcade Mode**: Klassischer Stage-Modus mit den Retro-Gegnern *Valcom*, *O'Neal* und *Pass*, verstecktem Ausgangsportal (Vorsicht: Portal ansprengen ruft Strafgegner!), Punktestand, Leben und Highscore.
  2. **Local Battle (1–2 Spieler + KI-Bots)**: Bis zu 4 Bomber auf einem PC (1 oder 2 menschliche Spieler an einer Tastatur + konfigurierbare KI-Bots in 3 Schwierigkeitsgraden).
  3. **Network Multiplayer (LAN & Internet über ENet)**:
     - **Host & Join** für bis zu 4 Spieler (freie Plätze können optional mit KI-Bots aufgefüllt werden).
     - **Automatische LAN-Spielsuche (UDP-Broadcast)** mit 1-Klick-Beitritt sowie direkter **IP:Port**-Verbindung (Standardport `7777` UDP).
     - Live-Lobby mit Ready-Status, synchronisierten Match-Einstellungen, Lobby-Chat und automatischer Bot-Übernahme bei Verbindungsabbruch.

---

## Steuerung

| Modus | Bewegung | Bombe legen |
| --- | --- | --- |
| **1P Arcade / Online / 1P Battle** | `W A S D` oder `Pfeiltasten` | `Leertaste` / `Enter` / `E` / `Z` |
| **2P Local Battle – Spieler 1** | `W A S D` | `Leertaste` / `Left Shift` / `E` |
| **2P Local Battle – Spieler 2** | `Pfeiltasten` | `Enter` / `Backspace` |

**Hotkeys:** `ESC` = Pause/Menü · `F2` = CRT-Scanlines umschalten · `M` = Ton an/aus

---

## Downloads (GitHub Releases)

Fertige Builds für **macOS (Universal Apple Silicon & Intel)**, **Windows (x86_64)** und **Linux (x86_64)** werden automatisch über GitHub Actions ([release.yml](.github/workflows/release.yml)) gebaut und auf der [Releases-Seite](https://github.com/krocon/bomb-runner/releases) veröffentlicht.

- Neues Release erstellen:
  ```bash
  git tag v1.0.1 && git push origin v1.0.1
  ```

---

## Starten

Voraussetzung: **Godot 4.x** (getestet mit Godot 4.7.2).

```bash
# Spiel starten
godot --path .

# Oder im Godot Editor öffnen
godot --editor --path .
```

### Netzwerk-Multiplayer lokal testen (2 Fenster)

Starte das Spiel zweimal auf demselben Rechner:
1. Instanz 1: **Network Multiplayer → Create Lobby** (Port `7777`).
2. Instanz 2: **Network Multiplayer → Connect to Host** (`127.0.0.1`, Port `7777`) oder direkt über **LAN Games (Auto-Scan)** beitreten.
3. Host klickt **Start Match!**

---

## Automatisierte Tests & Asset-Generator

```bash
# Unit-, KI- und Arcade-Simulationstest (headless)
godot --headless --path . res://tests/TestRunner.tscn

# Live 2-Prozess ENet-Netzwerktest (Host + Client)
godot --headless --path . res://tests/TestRunner.tscn -- --net-host &
sleep 0.6
godot --headless --path . res://tests/TestRunner.tscn -- --net-client

# Pixel-Art-Sprites & Chiptune-Audio neu generieren (Python 3 + NumPy)
python3 tools/generate_assets.py
```
