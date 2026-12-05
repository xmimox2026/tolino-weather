# Tolino Vision 3 HD – E-Ink Wetterdisplay

Stromsparendes Wetterdisplay für den **Tolino Vision 3 HD** (1072x1448 px, 300 ppi, Android 4.4.2).
Das Dashboard wird stündlich per GitHub Actions über die kostenlose Open-Meteo API (DWD ICON-D2) gerendert und über GitHub Pages als Schwarz-Weiß-PNG bereitgestellt.

## 1. Lokal testen

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python generate_weather.py
```

Erzeugt `weather.png` (1072x1448, 8-bit Graustufen) für Blankenfelde-Mahlow.

## 2. Auf GitHub pushen & GitHub Pages aktivieren

1. Neues Repository auf GitHub anlegen (z. B. `tolino-weather`).
2. Remote hinzufügen und pushen:
   ```bash
   git remote add origin git@github.com:<DEIN-USER>/tolino-weather.git
   git push -u origin main
   ```
3. In GitHub unter **Settings → Pages → Build and deployment → Source** auf **GitHub Actions** umstellen.
4. Optional unter **Actions → Update Weather Dashboard → Run workflow** manuell auslösen.
5. Danach ist das Bild unter `https://<DEIN-USER>.github.io/tolino-weather/weather.png` erreichbar.

## 3. Tolino Vision 3 HD (Firmware 15.2.0) rooten

> **Sicherheitshinweis:** Vor dem Flashen prüfen, ob die Firmware-Version auf dem Tolino exakt **15.2.0** ist.

1. `android-tools` (`adb` und `fastboot`) installieren (CachyOS/Arch):
   ```bash
   sudo pacman -S android-tools
   ```
2. In `tolino/` liegt das passende gerootete Boot-Image (`tolino-vision-4hd-cweiske-adb-root-boot-15.2.0.img` von Christian Weiske, kompatibel mit Tolino Vision 3 HD 15.2.0).
3. Tolino in den Fastboot-Modus versetzen:
   ```bash
   adb reboot bootloader
   ```
4. Boot-Image manuell flashen und neu starten:
   ```bash
   fastboot flash boot tolino/tolino-vision-4hd-cweiske-adb-root-boot-15.2.0.img
   fastboot reboot
   ```

## 4. Tolino-Client einrichten

1. In `tolino/update_weather.sh` die Variable `WEATHER_URL` auf deine GitHub-Pages-URL anpassen.
2. Dateien auf den Tolino kopieren:
   ```bash
   adb push tolino/curl /data/local/tmp/curl
   adb push tolino/cacert.pem /data/local/tmp/cacert.pem
   adb push tolino/update_weather.sh /data/local/tmp/update_weather.sh
   adb shell "chmod 755 /data/local/tmp/curl /data/local/tmp/update_weather.sh"
   ```
3. Testlauf auf dem Tolino:
   ```bash
   adb shell "/data/local/tmp/update_weather.sh"
   ```
