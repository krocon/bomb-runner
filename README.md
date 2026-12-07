# Bomb Runner — 1992 Dyna Blaster Edition

Ein Retro-Arcade-Spiel in **Godot 4**, originalgetreu angelehnt an **Dyna Blaster (Hudson Soft / Ubisoft, 1992 DOS & Amiga)** – mit 16-Bit-Pixel-Art, selbst synthetisierter Chiptune-Musik & Retro-SFX, CRT-Scanlines, allen 8 Original-Welten samt Bosskämpfen sowie **1–4-Spieler-Netzwerk-Multiplayer (Battle PvP & Co-Op-Kampagne)**.

---

## Features (Original 1992 Dyna Blaster Rekonstruktion)

- **Alle 8 Original-Welten (64 normale Stages + 8 Bosskämpfe = 72 Level)**
  1. **W1: The Wall** (Grüner Rasen, graue Pfeiler, braune Ziegel) — Boss: **Arion**
  2. **W2: Rock Mountains** (Felsboden, moosige Steinblöcke) — Boss: **Bubbles**
  3. **W3: River** (Türkis-blauer Flussübergang, Holz-/Steinblöcke) — Boss: **Arion**
  4. **W4: Forest** (Waldboden, Baumstumpf-Pfeiler, Beerenbüsche) — Boss: **Warp Man**
  5. **W5: Lava Cave** (Obsidianboden, glühende Magmablöcke) — Boss: **Bubbles**
  6. **W6: Inside Castle Part I** (Burghof-Schiefer, Festungspfeiler) — Boss: **Warp Man**
  7. **W7: Inside Castle Part II** (Purpur-Burgkammer, verzierte Ziegel) — Boss: **Black Bomberman**
  8. **W8: Final Chamber** (Mechanische Festung, Cyber-Kisten) — Endboss: **Black Bomberman**

- **Alle 6 klassischen Gegnertypen**: *Ballom*, *Onil*, *Minvo*, *Doria* (wanddurchlässig!), *Pass* und *Pontan* (schneller Wandgänger!).
- **Alle 11 Original-Handbuch-Power-Ups**:
  - **Flamme (Fire Up)**, **Full Fire**, **Bombe (Bomb Up)**, **Rollschuhe (Speed)**
  - **Fernbedienung (Remote Control)** – Bomben manuell mit `F` / `X` / `Shift` zünden!
  - **Bomb Pass** (durch Bomben laufen), **Wall Pass** (durch zerstörbare Blöcke laufen!)
  - **Fire Vest / Jacke** (zeitweise volle Explosions-Immunität), **1-UP (Spielfigur)**, **Bomb Kick** & **Cursed Skull** (übertragbare Flüche).
- **Authentische 1992er Regeln**: Blinkende blaue Ausgangstür öffnet erst nach Besiegen aller Gegner; wird sie angesprengt, spawnen Strafgegner und die Tür schließt wieder!
- **2 Spielfeldgrößen**:
  - **Classic 15×13** (Original-1992-Größe für knackige, enge Duelle)
  - **Large 19×15** (55 % größere Arena, ideal für 3–4 Spieler im Netzwerk)
- **Netzwerk-Multiplayer für 1–4 Spieler (LAN & Internet über ENet)**:
  - **Battle PvP (2–4 Spieler inkl. optionaler KI-Bots)** auf allen 8 Welten (15×13 oder 19×15)
  - **Co-Op Campaign (1–4 menschliche Spieler)** gemeinsam durch alle 8 Welten & Bosse (mit umschaltbarem Friendly Fire)
  - Automatische **LAN-Spielsuche (UDP-Broadcast)**, direkte **IP:Port**-Verbindung (`7777`), Live-Lobby mit Ready-System & Chat.

---

## Steuerung

| Modus | Bewegung | Bombe legen | Fernzünder (Remote) |
| --- | --- | --- | --- |
| **1P / Online (Battle & Co-Op)** | `W A S D` oder `Pfeiltasten` | `Leertaste` / `Enter` / `E` / `Z` | `F` / `X` / `Shift` |
| **2P Local – Spieler 1** | `W A S D` | `Leertaste` / `E` | `F` / `Q` |
| **2P Local – Spieler 2** | `Pfeiltasten` | `Enter` | `Backspace` / `Shift` |

**Hotkeys:** `ESC` = Pause/Menü · `F2` = CRT-Scanlines umschalten · `M` = Ton an/aus

---

## Downloads (GitHub Releases)

Fertige Builds für **macOS (Universal Apple Silicon & Intel)**, **Windows (x86_64)** und **Linux (x86_64)** werden automatisch über GitHub Actions ([release.yml](.github/workflows/release.yml)) gebaut und auf der [Releases-Seite](https://github.com/krocon/bomb-runner/releases) veröffentlicht.

---

## Starten & Tests (Godot 4.7+)

```bash
# Spiel starten
godot --path .

# Automatisierte Unit-, 8-Welten-, Boss- & Item-Tests
godot --headless --path . res://tests/TestRunner.tscn

# Live 2-Prozess ENet-Tests (Battle PvP & 1-4P Co-Op)
godot --headless --path . res://tests/TestRunner.tscn -- --net-host --coop &
sleep 0.6
godot --headless --path . res://tests/TestRunner.tscn -- --net-client --coop
```
