# MyIndicator — MetaTrader 5 Indicators

A small collection of custom MQL5 indicators for MT5:

| Indicator | File | Purpose |
|---|---|---|
| [TradingTimeZones](TradingTimeZones.mq5) | Time-zone / trading-session boxes | Up to 8 configurable sessions with from/to times, repeat rules, per-zone color + transparent fill |
| [RsiAlert](RsiAlert.mq5) | RSI overbought/oversold alert | Popup / sound / push alerts on RSI crosses + vertical line at the alerted bar, optional filter to alert only inside TradingTimeZones sessions |
| [LongShortPosition](LongShortPosition.mq5) | TradingView-style long/short tool | Drag-to-draw position boxes (entry/TP/SL) with R:R, lot calc, candle snapping, keyboard & dialog editing |

All three are **chart-window, non-buffer indicators** — they draw objects only and never trade.

---

## TradingTimeZones

Draws trading sessions as vertical-line pairs + transparent filled rectangles.

### Features
- Up to **8 zones**, each independently enabled (`Enable zone`)
- **From / To time** per zone (`HH:MM`, interpreted in *your* timezone; zones that cross midnight are supported automatically)
- **Repeat modes**: Daily · Weekly (chosen days of week) · Bi-Weekly · Monthly (day of month) · Every N days
- **Custom color and transparency per zone** (transparency simulated by blending with the chart background — MT5 objects have no native alpha)
- Optional zone-name labels; toggle fill/lines/labels independently
- Timezone handling: zone times given in your timezone; the broker/server offset is auto-detected (`Auto-detect broker server timezone`) or set manually — so a zone at "08:00" always means **your** 08:00, including DST changes
- Lightweight: only the visible chart range is drawn; redraws on new bar / scroll / resize

### Quick setup for GMT+7 (e.g. Vietnam/Thailand)
Keep `InpYourGmt = 7` and leave auto-detect on — done.

---

## RsiAlert

Standalone alert indicator; no plot, no repainting.

### Features
- Alert when **RSI crosses above an overbought level** (default 70) or **below an oversold level** (default 30)
- **RSI × signal-MA cross with midline filter**: alert when RSI crosses **above** its MA while still **below 50** (early buy momentum), or crosses **below** its MA while **above 50** (early sell momentum) — threshold via `InpMaLevel` (0 disables the filter); MA defaults to **SMMA 14** (smoothed), method selectable SMA/EMA/SMMA/LWMA
- Both triggers fire **once per crossed bar**, on **closed bars** only (the cross is evaluated on bar close, so no repainting); if both happen on the same bar the alert lists both lines
- Alert channels: popup `Alert()`, sound file, mobile push (`SendNotification`)
- **Vertical line on alert**: when an alert fires, a `OBJ_VLINE` is drawn at the alerted (closed) bar — **blue for cross-up (buy), red for cross-down (sell)**; style/width configurable (`InpLineStyle`, `InpLineWidth`), toggle off with `InpDrawVLine`, capped at `InpMaxLines` (oldest lines auto-removed), cleaned up on indicator removal unless `InpClearLines = false`
- Optional zone filter: `InpOnlyInZone = true` restricts alerts to bars that fall inside an active **TradingTimeZones** session (detected from its chart objects, so the indicators stay independent)
- Works on the timeframe of the chart it is attached to; create separate instances per timeframe

---

## LongShortPosition

TradingView-style risk/reward drawing tool for MT5, which has no built-in long/short position object in its drawing palette.

### Drawing
- Top-right toolbar: **LONG / SHORT / CLEAR**
- Click a button to arm the tool (chart panning is locked while armed), then **press–drag–release** on the chart:
  - press = entry price
  - vertical drag = **SL** distance (risk side; TP re-scales by the default R:R)
  - horizontal drag = box width
  - `Esc` = cancel drawing / disarm
- Each position = entry/TP/SL lines + transparent profit & risk boxes + labels showing price, distance in **points** and R:R

### Editing
- **Drag lines**: TP or SL move freely (clamped to the correct side of entry); dragging the entry moves the whole box keeping R:R
- **Double-click a line or anywhere inside the box** → the position is selected, **3 anchor points** appear on that line (start / middle / end, like TradingView), and the on-chart panel opens to set **SL distance (points)** and **risk ratio** numerically
- **Drag an anchor point**: vertically it moves the anchored line (dragging the entry line's anchor moves the whole box); horizontally the start/end anchors resize the box and the middle anchor slides it bar-by-bar
- **Keyboard** (after clicking/double-clicking a position to select it):
  - `↑` / `↓` — snap the line to the nearest candle OHLC (open/high/low/close) in that direction, searched across the box's candles
  - `←` / `→` — shift the whole box by one bar (entry snaps to the candle's open time)
  - `PageUp` / `PageDown` — move the selected line by a fixed step in points
  - `Delete` — **remove the whole selected position** (lines, boxes and labels; the anchor points mark the selected one)
- **Candle snapping**: while drawing, entry/SL snap to the nearest candle OHLC and the box aligns to bar opens; hold **Ctrl** to draw freehand (also disableable via input)

### Position sizing
Set `InpRiskAmount` (account currency) and the entry label shows the **lot size** that risks exactly that amount for the current SL distance (from symbol tick value).

---

## Installation

1. Copy the `.mq5` files into `<MT5 Data Folder>\MQL5\Indicators\` (or a subfolder, e.g. `MyIndicator\`)
   - In MT5: **File → Open Data Folder** → `MQL5\Indicators`
2. Compile in MetaEditor (`F7`), or compile headless:
   ```
   "C:\Program Files\MetaTrader 5\MetaEditor64.exe" /compile:"TradingTimeZones.mq5"
   ```
3. In MT5: refresh the Navigator (`F5`), drag the indicator onto a chart.
4. For mobile push alerts: enable **Tools → Options → Notifications** and put your MetaQuotes ID there.

## Notes & limitations
- Transparency is simulated by color-blending with the chart background (MT5 chart objects do not support per-object alpha)
- All drawings are ordinary chart objects — they are saved with chart templates (`F7 → Save as Template`)
- No trading operations are performed by any of these indicators

## License
MIT — use, modify and distribute freely.
