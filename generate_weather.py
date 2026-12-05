#!/usr/bin/env python3
"""Generate a high-contrast 1072x1448 grayscale PNG weather dashboard for Tolino Vision 3 HD."""

from __future__ import annotations

import math
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

import requests
from PIL import Image, ImageDraw, ImageFont

WIDTH = 1072
HEIGHT = 1448
MARGIN_X = 48
MARGIN_Y = 44
CONTENT_W = WIDTH - 2 * MARGIN_X

LAT = 52.33
LON = 13.40
TZ_NAME = "Europe/Berlin"
TZ = ZoneInfo(TZ_NAME)
LOCATION_NAME = "Blankenfelde-Mahlow"

BASE_DIR = Path(__file__).resolve().parent
OUTPUT_PATH = BASE_DIR / "weather.png"
OUTPUT_JPG_PATH = BASE_DIR / "weather.jpg"

WEEKDAYS_DE = [
    "Montag",
    "Dienstag",
    "Mittwoch",
    "Donnerstag",
    "Freitag",
    "Samstag",
    "Sonntag",
]

MONTHS_DE = [
    "Januar",
    "Februar",
    "März",
    "April",
    "Mai",
    "Juni",
    "Juli",
    "August",
    "September",
    "Oktober",
    "November",
    "Dezember",
]

WMO_LABELS_DE = {
    0: "Klar",
    1: "Überwiegend klar",
    2: "Teilweise bewölkt",
    3: "Bedeckt",
    45: "Nebel",
    48: "Raureifnebel",
    51: "Leichter Nieselregen",
    53: "Nieselregen",
    55: "Starker Nieselregen",
    56: "Gefrierender Niesel",
    57: "Starker gefr. Niesel",
    61: "Leichter Regen",
    63: "Regen",
    65: "Starker Regen",
    66: "Gefrierender Regen",
    67: "Starker gefr. Regen",
    71: "Leichter Schneefall",
    73: "Schneefall",
    75: "Starker Schneefall",
    77: "Schneegriesel",
    80: "Leichte Schauer",
    81: "Regenschauer",
    82: "Starke Schauer",
    85: "Leichte Schneeschauer",
    86: "Schneeschauer",
    95: "Gewitter",
    96: "Gewitter mit Hagel",
    99: "Starkes Gewitter",
}


def load_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    candidates = (
        [
            BASE_DIR / "fonts" / "NotoSans-Bold.ttf",
            Path("/usr/share/fonts/noto/NotoSans-Bold.ttf"),
            Path("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"),
            Path("/usr/share/fonts/TTF/DejaVuSans-Bold.ttf"),
        ]
        if bold
        else [
            BASE_DIR / "fonts" / "NotoSans-Regular.ttf",
            Path("/usr/share/fonts/noto/NotoSans-Regular.ttf"),
            Path("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"),
            Path("/usr/share/fonts/TTF/DejaVuSans.ttf"),
        ]
    )
    for path in candidates:
        if path.exists():
            return ImageFont.truetype(str(path), size=size)
    raise FileNotFoundError(f"No suitable font found (bold={bold})")


def fetch_weather() -> dict:
    url = "https://api.open-meteo.com/v1/dwd-icon"
    params = {
        "latitude": LAT,
        "longitude": LON,
        "timezone": TZ_NAME,
        "forecast_days": 6,
        "current": "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,is_day",
        "hourly": "temperature_2m,weather_code,precipitation_probability,is_day",
        "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset",
    }
    resp = requests.get(url, params=params, timeout=20)
    resp.raise_for_status()
    return resp.json()


def wmo_category(code: int) -> str:
    if code in (0, 1):
        return "clear"
    if code == 2:
        return "partly_cloudy"
    if code == 3:
        return "cloudy"
    if code in (45, 48):
        return "fog"
    if code in (51, 53, 55, 56, 57, 61, 63, 66, 80, 81):
        return "rain"
    if code in (65, 67, 82):
        return "heavy_rain"
    if code in (71, 73, 75, 77, 85, 86):
        return "snow"
    if code in (95, 96, 99):
        return "thunder"
    return "cloudy"


def draw_sun(draw: ImageDraw.ImageDraw, cx: float, cy: float, r: float, stroke: int) -> None:
    draw.ellipse(
        [cx - r, cy - r, cx + r, cy + r],
        fill=255,
        outline=0,
        width=stroke,
    )
    ray_in = r * 1.38
    ray_out = r * 1.88
    for i in range(8):
        angle = math.radians(i * 45)
        x1 = cx + math.cos(angle) * ray_in
        y1 = cy + math.sin(angle) * ray_in
        x2 = cx + math.cos(angle) * ray_out
        y2 = cy + math.sin(angle) * ray_out
        draw.line([x1, y1, x2, y2], fill=0, width=stroke)


def draw_moon(draw: ImageDraw.ImageDraw, cx: float, cy: float, r: float, stroke: int) -> None:
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=0)
    offset_x = r * 0.48
    offset_y = -r * 0.25
    draw.ellipse(
        [
            cx - r * 0.85 + offset_x,
            cy - r * 0.85 + offset_y,
            cx + r * 0.85 + offset_x,
            cy + r * 0.85 + offset_y,
        ],
        fill=255,
    )
    # Re-stroke outer crescent edge slightly for crispness
    draw.arc([cx - r, cy - r, cx + r, cy + r], start=85, end=310, fill=0, width=max(2, stroke // 2))


def draw_cloud(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    w: float,
    stroke: int,
    filled: bool = False,
) -> None:
    # Base rectangle + 3 overlapping circles, then clean outline
    h = w * 0.44
    left = cx - w * 0.46
    right = cx + w * 0.46
    bottom = cy + h * 0.55

    r1 = w * 0.20
    c1 = (cx - w * 0.24, bottom - r1 * 0.95)
    r2 = w * 0.27
    c2 = (cx - w * 0.02, bottom - r2 * 1.15)
    r3 = w * 0.19
    c3 = (cx + w * 0.24, bottom - r3 * 0.90)

    fill_col = 0 if filled else 255
    # Fill silhouette first
    for (x, y), r in ((c1, r1), (c2, r2), (c3, r3)):
        draw.ellipse([x - r, y - r, x + r, y + r], fill=fill_col, outline=0, width=stroke)
    draw.rounded_rectangle(
        [left, bottom - r1 * 1.1, right, bottom],
        radius=r1 * 0.55,
        fill=fill_col,
        outline=0,
        width=stroke,
    )
    # Cover internal strokes cleanly (slightly higher rect overlap to avoid 1px seam)
    for (x, y), r in ((c1, r1), (c2, r2), (c3, r3)):
        ir = max(1, r - stroke + 0.5)
        draw.ellipse([x - ir, y - ir, x + ir, y + ir], fill=fill_col)
    draw.rounded_rectangle(
        [left + stroke, bottom - r1 * 1.25 + stroke, right - stroke, bottom - stroke],
        radius=max(1, r1 * 0.55 - stroke),
        fill=fill_col,
    )


def draw_rain_drops(
    draw: ImageDraw.ImageDraw,
    cx: float,
    top_y: float,
    span_w: float,
    drop_len: float,
    stroke: int,
    count: int = 3,
) -> None:
    xs = [cx + (i - (count - 1) / 2) * (span_w / max(1, count)) for i in range(count)]
    dx = -drop_len * 0.28
    for x in xs:
        draw.line([x, top_y, x + dx, top_y + drop_len], fill=0, width=stroke)


def draw_snowflake(draw: ImageDraw.ImageDraw, cx: float, cy: float, r: float, stroke: int) -> None:
    for deg in (0, 60, 120):
        ang = math.radians(deg)
        x1 = cx - math.cos(ang) * r
        y1 = cy - math.sin(ang) * r
        x2 = cx + math.cos(ang) * r
        y2 = cy + math.sin(ang) * r
        draw.line([x1, y1, x2, y2], fill=0, width=stroke)


def draw_weather_icon(
    draw: ImageDraw.ImageDraw,
    x: float,
    y: float,
    size: float,
    code: int,
    is_day: bool = True,
) -> None:
    cat = wmo_category(code)
    cx = x + size / 2
    cy = y + size / 2
    stroke = max(3, round(size * 0.048))

    if cat == "clear":
        if is_day:
            draw_sun(draw, cx, cy, size * 0.21, stroke)
        else:
            draw_moon(draw, cx, cy, size * 0.25, stroke)
    elif cat == "partly_cloudy":
        if is_day:
            draw_sun(draw, cx - size * 0.16, cy - size * 0.15, size * 0.13, max(2, stroke - 1))
        else:
            draw_moon(draw, cx - size * 0.16, cy - size * 0.15, size * 0.15, max(2, stroke - 1))
        draw_cloud(draw, cx + size * 0.08, cy + size * 0.08, size * 0.66, stroke)
    elif cat == "cloudy":
        draw_cloud(draw, cx + size * 0.06, cy - size * 0.10, size * 0.56, max(2, stroke - 1))
        draw_cloud(draw, cx - size * 0.04, cy + size * 0.08, size * 0.72, stroke)
    elif cat == "fog":
        draw_cloud(draw, cx, cy - size * 0.14, size * 0.68, stroke)
        for i, factor in enumerate((0.15, 0.28, 0.40)):
            ly = cy + size * factor
            inset = size * (0.14 if i % 2 == 0 else 0.20)
            draw.line([x + inset, ly, x + size - inset, ly], fill=0, width=stroke)
    elif cat == "rain":
        draw_cloud(draw, cx, cy - size * 0.12, size * 0.72, stroke)
        draw_rain_drops(draw, cx, cy + size * 0.18, size * 0.50, size * 0.20, stroke, count=3)
    elif cat == "heavy_rain":
        draw_cloud(draw, cx, cy - size * 0.13, size * 0.74, stroke, filled=True)
        draw_rain_drops(draw, cx, cy + size * 0.17, size * 0.56, size * 0.24, stroke, count=4)
    elif cat == "snow":
        draw_cloud(draw, cx, cy - size * 0.13, size * 0.72, stroke)
        flake_r = size * 0.08
        for fx in (cx - size * 0.18, cx, cx + size * 0.18):
            fy = cy + size * (0.28 if fx != cx else 0.22)
            draw_snowflake(draw, fx, fy, flake_r, max(2, stroke - 1))
    elif cat == "thunder":
        draw_cloud(draw, cx, cy - size * 0.14, size * 0.74, stroke, filled=True)
        bolt = [
            (cx + size * 0.04, cy + size * 0.12),
            (cx - size * 0.09, cy + size * 0.29),
            (cx + size * 0.02, cy + size * 0.29),
            (cx - size * 0.07, cy + size * 0.45),
        ]
        draw.line(bolt, fill=0, width=max(3, stroke + 1))


def draw_droplet_icon(draw: ImageDraw.ImageDraw, cx: float, cy: float, size: float) -> None:
    r = size * 0.30
    top = (cx, cy - size * 0.45)
    left = (cx - r * 0.92, cy + size * 0.02)
    right = (cx + r * 0.92, cy + size * 0.02)
    draw.polygon([top, left, right], fill=0)
    draw.ellipse([cx - r, cy - r * 0.4, cx + r, cy + r * 1.5], fill=0)


def fmt_temp(val: float) -> str:
    return f"{round(val)}°"


def text_size(draw: ImageDraw.ImageDraw, text: str, font: ImageFont.FreeTypeFont) -> tuple[int, int]:
    bbox = draw.textbbox((0, 0), text, font=font)
    return bbox[2] - bbox[0], bbox[3] - bbox[1]


def render_dashboard(data: dict, out_path: Path) -> None:
    img = Image.new("L", (WIDTH, HEIGHT), 255)
    draw = ImageDraw.Draw(img)

    # Fonts
    f_city = load_font(44, bold=True)
    f_date = load_font(26, bold=False)
    f_stamp = load_font(24, bold=True)

    f_temp_hero = load_font(144, bold=True)
    f_cond_hero = load_font(30, bold=True)
    f_meta_lbl = load_font(23, bold=False)
    f_meta_val = load_font(27, bold=True)

    f_sec = load_font(22, bold=True)
    f_hr_time = load_font(26, bold=True)
    f_hr_temp = load_font(34, bold=True)
    f_hr_prob = load_font(23, bold=False)

    f_day_name = load_font(32, bold=True)
    f_day_date = load_font(22, bold=False)
    f_day_prob = load_font(26, bold=False)
    f_day_temp = load_font(34, bold=True)

    now = datetime.now(TZ)
    weekday_de = WEEKDAYS_DE[now.weekday()]
    month_de = MONTHS_DE[now.month - 1]
    date_str = f"{weekday_de}, {now.day:02d}. {month_de} {now.year}"
    stamp_str = f"Stand: {now.strftime('%H:%M')}"

    # 1. HEADER
    draw.text((MARGIN_X, MARGIN_Y), LOCATION_NAME, fill=0, font=f_city)
    draw.text((MARGIN_X, MARGIN_Y + 60), date_str, fill=0, font=f_date)

    sw, _ = text_size(draw, stamp_str, f_stamp)
    draw.text((WIDTH - MARGIN_X - sw, MARGIN_Y + 12), stamp_str, fill=0, font=f_stamp)

    y_div1 = 172
    draw.line([(MARGIN_X, y_div1), (WIDTH - MARGIN_X, y_div1)], fill=0, width=4)

    # 2. CURRENT WEATHER
    cur = data["current"]
    daily = data["daily"]
    cur_temp = cur["temperature_2m"]
    cur_app = cur["apparent_temperature"]
    cur_code = int(cur["weather_code"])
    cur_wind = cur["wind_speed_10m"]
    cur_is_day = bool(cur.get("is_day", 1))

    today_min = daily["temperature_2m_min"][0]
    today_max = daily["temperature_2m_max"][0]
    sunrise_dt = datetime.fromisoformat(daily["sunrise"][0])
    sunset_dt = datetime.fromisoformat(daily["sunset"][0])
    sunrise_str = sunrise_dt.strftime("%H:%M")
    sunset_str = sunset_dt.strftime("%H:%M")

    y_cur_top = 200
    draw_weather_icon(draw, MARGIN_X + 6, y_cur_top + 14, 210, cur_code, is_day=cur_is_day)

    temp_str = fmt_temp(cur_temp)
    tx = MARGIN_X + 245
    ty = y_cur_top + 10
    draw.text((tx, ty), temp_str, fill=0, font=f_temp_hero)

    cond_str = WMO_LABELS_DE.get(cur_code, f"Code {cur_code}")
    draw.text((tx + 6, ty + 186), cond_str, fill=0, font=f_cond_hero)

    # Right compact stats block
    meta_x_lbl = WIDTH - MARGIN_X - 310
    meta_x_val = WIDTH - MARGIN_X
    meta_rows = [
        ("Gefühlt", fmt_temp(cur_app)),
        ("Min / Max", f"{fmt_temp(today_min)} / {fmt_temp(today_max)}"),
        ("Wind", f"{round(cur_wind)} km/h"),
        ("Sonne", f"{sunrise_str}–{sunset_str}"),
    ]
    for idx, (lbl, val) in enumerate(meta_rows):
        ry = y_cur_top + 26 + idx * 54
        draw.text((meta_x_lbl, ry + 3), lbl, fill=0, font=f_meta_lbl)
        vw, _ = text_size(draw, val, f_meta_val)
        draw.text((meta_x_val - vw, ry), val, fill=0, font=f_meta_val)

    y_div2 = 486
    draw.line([(MARGIN_X, y_div2), (WIDTH - MARGIN_X, y_div2)], fill=0, width=4)

    # 3. HOURLY ROLLING FORECAST (next 6 hours)
    draw.text((MARGIN_X, y_div2 + 22), "NÄCHSTE 6 STUNDEN", fill=0, font=f_sec)

    hourly = data["hourly"]
    h_times = hourly["time"]
    h_temps = hourly["temperature_2m"]
    h_codes = hourly["weather_code"]
    h_probs = hourly["precipitation_probability"]
    h_is_day = hourly["is_day"]

    # Find first hourly index >= current hour (rounded down to hour)
    cur_hour_key = now.strftime("%Y-%m-%dT%H:00")
    start_idx = 0
    for i, ts in enumerate(h_times):
        if ts >= cur_hour_key:
            start_idx = i
            break

    col_w = CONTENT_W / 6
    y_hr_top = y_div2 + 68
    for col in range(6):
        idx = min(start_idx + col, len(h_times) - 1)
        col_cx = MARGIN_X + col_w * (col + 0.5)

        dt_h = datetime.fromisoformat(h_times[idx])
        t_label = dt_h.strftime("%H:%M")
        tw, _ = text_size(draw, t_label, f_hr_time)
        draw.text((col_cx - tw / 2, y_hr_top), t_label, fill=0, font=f_hr_time)

        icon_s = 82
        draw_weather_icon(
            draw,
            col_cx - icon_s / 2,
            y_hr_top + 44,
            icon_s,
            int(h_codes[idx]),
            is_day=bool(h_is_day[idx]),
        )

        ht_str = fmt_temp(h_temps[idx])
        htw, _ = text_size(draw, ht_str, f_hr_temp)
        draw.text((col_cx - htw / 2, y_hr_top + 140), ht_str, fill=0, font=f_hr_temp)

        prob_val = int(round(h_probs[idx] or 0))
        prob_str = f"{prob_val}%"
        pw, _ = text_size(draw, prob_str, f_hr_prob)
        drop_s = 16
        total_pw = drop_s + 6 + pw
        px_start = col_cx - total_pw / 2
        draw_droplet_icon(draw, px_start + drop_s / 2, y_hr_top + 206, drop_s)
        draw.text((px_start + drop_s + 6, y_hr_top + 190), prob_str, fill=0, font=f_hr_prob)

    y_div3 = 788
    draw.line([(MARGIN_X, y_div3), (WIDTH - MARGIN_X, y_div3)], fill=0, width=4)

    # 4. 5-DAY FORECAST (next 5 days starting tomorrow)
    draw.text((MARGIN_X, y_div3 + 22), "5-TAGE-VORHERSAGE", fill=0, font=f_sec)

    y_days_top = y_div3 + 68
    row_h = 108
    for d_idx in range(1, 6):
        row_y = y_days_top + (d_idx - 1) * row_h
        if d_idx > 1:
            draw.line([(MARGIN_X, row_y), (WIDTH - MARGIN_X, row_y)], fill=0, width=2)

        d_dt = datetime.fromisoformat(daily["time"][d_idx])
        d_name = WEEKDAYS_DE[d_dt.weekday()]
        d_short = d_dt.strftime("%d.%m.")
        d_code = int(daily["weather_code"][d_idx])
        d_prob = int(round(daily["precipitation_probability_max"][d_idx] or 0))
        d_min = daily["temperature_2m_min"][d_idx]
        d_max = daily["temperature_2m_max"][d_idx]

        # Weekday + short date
        draw.text((MARGIN_X, row_y + 20), d_name, fill=0, font=f_day_name)
        draw.text((MARGIN_X, row_y + 62), d_short, fill=0, font=f_day_date)

        # Weather icon
        draw_weather_icon(draw, MARGIN_X + 275, row_y + 18, 72, d_code, is_day=True)

        # Condition label (short)
        d_cond = WMO_LABELS_DE.get(d_code, "")
        if len(d_cond) > 18:
            d_cond = d_cond[:17] + "…"
        draw.text((MARGIN_X + 370, row_y + 38), d_cond, fill=0, font=f_day_date)

        # Rain %
        prob_str = f"{d_prob}%"
        draw_droplet_icon(draw, MARGIN_X + 645, row_y + 54, 18)
        draw.text((MARGIN_X + 662, row_y + 34), prob_str, fill=0, font=f_day_prob)

        # Min / Max
        mm_str = f"{fmt_temp(d_min)} / {fmt_temp(d_max)}"
        mmw, _ = text_size(draw, mm_str, f_day_temp)
        draw.text((WIDTH - MARGIN_X - mmw, row_y + 30), mm_str, fill=0, font=f_day_temp)

    img.save(out_path, format="PNG", optimize=True)
    img.convert("RGB").save(
        OUTPUT_JPG_PATH,
        format="JPEG",
        quality=95,
        progressive=False,
        subsampling=0,
    )


def main() -> None:
    data = fetch_weather()
    render_dashboard(data, OUTPUT_PATH)
    print(f"Generated {OUTPUT_PATH} and {OUTPUT_JPG_PATH} ({WIDTH}x{HEIGHT})")


if __name__ == "__main__":
    main()
