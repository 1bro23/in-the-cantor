//+------------------------------------------------------------------+
//|                                             LongShortPosition.mq5|
//|  TradingView-style long/short position tool for MT5:             |
//|    - click LONG/SHORT button, then click on chart                |
//|    - entry / TP / SL lines + transparent profit & risk boxes     |
//|    - drag the lines to adjust; drag ENTRY moves the whole box    |
//|    - shows pips, R:R and (optionally) position size for risk     |
//|    - double-click a position -> 3 anchor points + edit panel     |
//|    - press Delete to remove the whole selected position          |
//|    - delete any line of a position to remove the whole group     |
//+------------------------------------------------------------------+
#property copyright "LongShortPosition"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "=== Creation defaults ==="
input int    InpDefaultDistPoints = 300;    // Default TP distance from entry (points)
input double InpDefaultRR         = 2.0;    // Default reward:risk (TP/SL ratio)
input int    InpBoxBars           = 30;     // Box width (bars)
input int    InpMaxPositions      = 20;     // Max simultaneous positions

input group "=== Candle snapping (while drawing) ==="
input bool   InpSnapCandle        = true;   // Snap drawing to nearest candle (hold Ctrl to disable)
input int    InpSnapDistPoints    = 150;    // Max price snap distance (points)
input int    InpSnapBars          = 15;     // Neighbour candles to search around cursor (5-15 typical)

input group "=== Keyboard adjust (after clicking a line) ==="
input int    InpStepPoints        = 10;     // Fallback step when no candle OHLC found (points)
input int    InpStepBigPoints     = 100;    // PageUp/PageDown step (points)

input group "=== Appearance ==="
input color  InpColorEntry   = clrWhite;        // Entry line color
input color  InpColorTP      = clrMediumSeaGreen; // TP line color
input color  InpColorSL      = clrIndianRed;    // SL line color
input int    InpLineWidth    = 2;               // Line width
input int    InpFillTransp   = 80;              // Box fill transparency % (0..95)
input int    InpFontSize     = 9;               // Label font size

input group "=== Position sizing (optional) ==="
input double InpRiskAmount   = 0;         // Money risked per trade, account currency (0 = hide lots)

//+------------------------------------------------------------------+
//| State                                                            |
//+------------------------------------------------------------------+
struct LSP_Pos
  {
   int               id;
   int               dir;      // +1 long, -1 short
   datetime          t1, t2;
   double            entry, tp, sl;
   int               result;   // 0 open, +1 win (TP hit), -1 loss (SL hit)
   double            prevLp;   // last price seen for edge-triggered crossing
   string            sig;      // registered stats signature (idempotent count)
  };

LSP_Pos  g_pos[];
int      g_nextId = 1;
int      g_mode   = 0;     // arming mode: 0 none, +1 long, -1 short
int      g_dragId = 0;     // id of position currently being dragged into shape
uint     g_lastTextMs   = 0;   // 30fps throttle for label-text rebuilds
int      g_textPending  = 0;   // position whose text was skipped, needs refresh
int      g_selId        = 0;   // selected position (keyboard adjust target)
string   g_selTail      = "";  // which line: "E","T","S"
bool     g_panelOpen    = false;
int      g_panelId      = 0;
int      g_dotsId       = 0;     // position showing the 3 anchor points
uint     g_lastClickTick = 0;  // double-click detection
string   g_lastClickObj  = "";
bool     g_ctrlDown      = false;  // real Ctrl state from key events
uint     g_lastClickMs   = 0;      // double-click on chart (pixel based)
int      g_lastClickX    = 0;
int      g_lastClickY    = 0;
bool     g_editFocus     = false;  // cursor inside an edit box (block Delete key)
bool     g_prevDown      = false;  // left button state on the previous mouse event
int      g_anchorIdx     = 0;      // anchor point currently dragged (1..3, 0 = none)
bool     g_anchorHover   = false;  // cursor over an anchor (chart panning off)
int      g_wins          = 0;      // session statistics
int      g_losses        = 0;
datetime g_mouseT      = 0;        // latest mouse position (for drag snapping)
double   g_mouseP      = 0;
bool     g_mouseValid  = false;
string   g_counted[];              // signatures of already-counted positions

const string BTN_LONG  = "LSPB_LONG";
const string BTN_SHORT = "LSPB_SHORT";
const string BTN_CLEAR = "LSPB_CLEAR";

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
string Pfx(const int id)
  {
   return(StringFormat("LSP_%d_", id));
  }

int IdFromName(const string nm)
  {
   if(StringFind(nm, "LSP_") != 0)
      return(-1);
   int p2 = StringFind(nm, "_", 4);
   if(p2 < 0)
      return(-1);
   return((int)StringToInteger(StringSubstr(nm, 4, p2 - 4)));
  }

//+------------------------------------------------------------------+
//| 30fps throttle: allow full (text) refresh at most every 33 ms    |
//+------------------------------------------------------------------+
bool TextDue()
  {
   uint now = GetTickCount();
   if((int)(now - g_lastTextMs) >= 33)
     {
      g_lastTextMs = now;
      return(true);
     }
   return(false);
  }

color BlendColor(const color fg, const color bg, const double alpha)
  {
   int fr = (int)fg & 0xFF, fgn = ((int)fg >> 8) & 0xFF, fb = ((int)fg >> 16) & 0xFF;
   int br = (int)bg & 0xFF, bgn = ((int)bg >> 8) & 0xFF, bb = ((int)bg >> 16) & 0xFF;
   int r = (int)MathRound(br + (fr - br) * alpha);
   int g = (int)MathRound(bgn + (fgn - bgn) * alpha);
   int b = (int)MathRound(bb + (fb - bb) * alpha);
   return((color)((r & 0xFF) | ((g & 0xFF) << 8) | ((b & 0xFF) << 16)));
  }

//+------------------------------------------------------------------+
//| Live price & progress math                                       |
//+------------------------------------------------------------------+
double LastPrice()
  {
   double lp = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(lp <= 0)
      lp = SymbolInfoDouble(_Symbol, SYMBOL_LAST);
   if(lp <= 0)
      lp = iClose(_Symbol, _Period, 0);
   return(lp);
  }

//--- band = entry..(clamped live price) on the current side; pct = progress %
void ComputeProgress(const LSP_Pos &p, const double lp,
                     double &bandA, double &bandB, bool &profit, int &pct)
  {
   //--- finished positions: band freezes at the actual TP/SL hit level
   if(p.result != 0)
     {
      bandA  = p.entry;
      bandB  = (p.result > 0) ? p.tp : p.sl;
      profit = (p.result > 0);
      pct    = 100;
      return;
     }
   double slDist = MathAbs(p.entry - p.sl);
   double tpDist = MathAbs(p.tp - p.entry);
   profit = (p.dir > 0) ? (lp >= p.entry) : (lp <= p.entry);
   if(profit)
     {
      double cl = (p.dir > 0) ? MathMin(lp, p.tp) : MathMax(lp, p.tp);
      bandA = p.entry;
      bandB = cl;
      pct   = (tpDist > 0) ? (int)MathRound(MathAbs(cl - p.entry) / tpDist * 100.0) : 0;
     }
   else
     {
      double cl = (p.dir > 0) ? MathMax(lp, p.sl) : MathMin(lp, p.sl);
      bandA = p.entry;
      bandB = cl;
      pct   = (slDist > 0) ? (int)MathRound(MathAbs(cl - p.entry) / slDist * 100.0) : 0;
     }
  }

//+------------------------------------------------------------------+
//| Per-symbol persistent stats (MQL5\Files\LSP_stats_<SYMBOL>.csv)  |
//| line 1: wins,losses  following: signature of every counted box   |
//+------------------------------------------------------------------+
string SignatureOf(const LSP_Pos &p)
  {
   return(StringFormat("%I64d_%d_%s_%s_%s", (long)p.t1, p.dir,
          DoubleToString(p.entry, _Digits), DoubleToString(p.tp, _Digits),
          DoubleToString(p.sl, _Digits)));
  }

bool HasSig(const string sig)
  {
   for(int i = 0; i < ArraySize(g_counted); i++)
      if(g_counted[i] == sig)
         return(true);
   return(false);
  }

void AddSig(const string sig)
  {
   if(ArraySize(g_counted) >= 5000 || HasSig(sig))
      return;
   int n = ArraySize(g_counted);
   ArrayResize(g_counted, n + 1);
   g_counted[n] = sig;
  }

void RemoveSig(const string sig)
  {
   for(int i = 0; i < ArraySize(g_counted); i++)
      if(g_counted[i] == sig)
        {
         ArrayRemove(g_counted, i, 1);
         return;
        }
  }

string StatsFileName()
  {
   return("LSP_stats_" + _Symbol + ".csv");
  }

void LoadStats()
  {
   g_wins = 0;
   g_losses = 0;
   ArrayResize(g_counted, 0);
   if(!FileIsExist(StatsFileName()))
      return;
   //--- plain text: line 1 = "wins,losses", following lines = signatures
   //    (FileWriteInteger concatenates digits without separators, so we
   //     must write/read whole lines as text)
   int h = FileOpen(StatsFileName(), FILE_READ | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
      return;
   string line = FileReadString(h);
   string parts[];
   if(StringSplit(line, ',', parts) >= 2)
     {
      g_wins   = (int)StringToInteger(parts[0]);
      g_losses = (int)StringToInteger(parts[1]);
     }
   while(!FileIsEnding(h))
     {
      string s = FileReadString(h);
      if(StringLen(s) > 0)
        {
         int n = ArraySize(g_counted);
         ArrayResize(g_counted, n + 1);
         g_counted[n] = s;
        }
     }
   FileClose(h);
  }

void SaveStats()
  {
   int h = FileOpen(StatsFileName(), FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
     {
      Print("LongShortPosition: cannot write stats file ", StatsFileName());
      return;
     }
   FileWriteString(h, StringFormat("%d,%d\n", g_wins, g_losses));
   for(int i = 0; i < ArraySize(g_counted); i++)
      FileWriteString(h, g_counted[i] + "\n");
   FileClose(h);
  }

//+------------------------------------------------------------------+
//| Assign result to a position (dedup by signature + persists)      |
//+------------------------------------------------------------------+
void SetResult(const int i, const int res)
  {
   if(res == 0)   // reset (re-evaluation after an edit)
     {
      string oldSig = SignatureOf(g_pos[i]);
      if(g_pos[i].result > 0 && g_wins > 0)
         g_wins--;
      else
         if(g_pos[i].result < 0 && g_losses > 0)
            g_losses--;
      RemoveSig(oldSig);
      g_pos[i].result = 0;
      UpdateStats();
      SaveStats();
      return;
     }

   g_pos[i].result = res;
   string sig = SignatureOf(g_pos[i]);
   if(HasSig(sig))
     {
      UpdateStats();          // already counted (other chart/session)
      return;
     }
   AddSig(sig);
   if(res > 0)
      g_wins++;
   else
      g_losses++;
   UpdateStats();
   SaveStats();
  }

//+------------------------------------------------------------------+
//| Align box end (t2) to the bar where TP/SL was hit (for resolved  |
//| positions); open positions keep the default width                |
//+------------------------------------------------------------------+
void AlignEndToHit(const int i)
  {
   LSP_Pos p = g_pos[i];
   if(p.result == 0)
      return;
   int startBar = iBarShift(_Symbol, _Period, (datetime)p.t1);
   if(startBar < 0)
      startBar = iBars(_Symbol, _Period) - 1;
   for(int b = startBar; b >= 0; b--)
     {
      bool winHit  = (p.dir > 0) ? (iHigh(_Symbol, _Period, b) >= p.tp) : (iLow(_Symbol, _Period, b) <= p.tp);
      bool lossHit = (p.dir > 0) ? (iLow(_Symbol, _Period, b) <= p.sl)  : (iHigh(_Symbol, _Period, b) >= p.sl);
      bool hit     = (p.result > 0) ? winHit : lossHit;
      if(hit)
        {
         datetime bt = iTime(_Symbol, _Period, b);
         if(bt != 0)
           {
            p.t2 = (datetime)((long)bt + PeriodSeconds());   // box ends just past the hit candle
            g_pos[i] = p;
           }
         return;
        }
     }
  }

//+------------------------------------------------------------------+
//| Resolve outcome from bar history, entry time -> now.             |
//| A box drawn on past candles counts as soon as TP/SL was touched. |
//| Same-bar double-touch heuristic: bar open side of the midpoint   |
//| decides which level was hit first.                               |
//+------------------------------------------------------------------+
void ResolvePosition(const int i)
  {
   LSP_Pos p = g_pos[i];
   if(p.result != 0)
      SetResult(i, 0);                 // re-evaluate after edits
   if(p.tp == p.sl)
      return;

   int startBar = iBarShift(_Symbol, _Period, (datetime)p.t1);
   if(startBar < 0)
      startBar = iBars(_Symbol, _Period) - 1;

   for(int b = startBar; b >= 0; b--)
     {
      double hi = iHigh(_Symbol, _Period, b);
      double lo = iLow(_Symbol, _Period, b);
      double op = iOpen(_Symbol, _Period, b);
      if(hi == 0 || hi == EMPTY_VALUE)
         continue;
      bool hitT = (p.dir > 0) ? (hi >= p.tp) : (lo <= p.tp);
      bool hitS = (p.dir > 0) ? (lo <= p.sl) : (hi >= p.sl);
      if(hitT && hitS)
        {
         double mid = (p.tp + p.sl) / 2.0;
         bool firstT = (p.dir > 0) ? (op > mid) : (op < mid);
         g_pos[i].t2 = (datetime)((long)iTime(_Symbol, _Period, b) + PeriodSeconds());
         SetResult(i, firstT ? 1 : -1);
         return;
        }
      if(hitT)
        {
         g_pos[i].t2 = (datetime)((long)iTime(_Symbol, _Period, b) + PeriodSeconds());
         SetResult(i, 1);
         return;
        }
      if(hitS)
        {
         g_pos[i].t2 = (datetime)((long)iTime(_Symbol, _Period, b) + PeriodSeconds());
         SetResult(i, -1);
         return;
        }
     }
  }

//+------------------------------------------------------------------+
//| Per-tick: move progress bands, detect TP/SL hits, update stats   |
//+------------------------------------------------------------------+
void UpdateProgressAll()
  {
   if(ArraySize(g_pos) == 0)
      return;
   double lp = LastPrice();
   if(lp <= 0)
      return;
   static double lastLp = 0;
   if(lp == lastLp)
      return;                       // nothing moved since last tick
   lastLp = lp;

   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      if(g_pos[i].result == 0 && g_pos[i].prevLp > 0)
        {
         //--- edge-triggered: count only a real crossing since the last tick,
         //    not a price that merely sits beyond the level (prevents adopted
         //    old boxes from retro-counting)
         double prev = g_pos[i].prevLp;
         bool win  = (g_pos[i].dir > 0) ? (prev < g_pos[i].tp && lp >= g_pos[i].tp)
                                        : (prev > g_pos[i].tp && lp <= g_pos[i].tp);
         bool loss = (g_pos[i].dir > 0) ? (prev > g_pos[i].sl && lp <= g_pos[i].sl)
                                        : (prev < g_pos[i].sl && lp >= g_pos[i].sl);
         if(win || loss)
           {
            datetime bt = iTime(_Symbol, _Period, 0);
            if(bt != 0)
               g_pos[i].t2 = (datetime)((long)bt + PeriodSeconds());  // end at hit bar
            SetResult(i, win ? 1 : -1);
           }
        }
      g_pos[i].prevLp = lp;
      UpdatePos(g_pos[i], true);
     }
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Win/loss statistics label                                        |
//+------------------------------------------------------------------+
void UpdateStats()
  {
   string nm = "LSPB_STAT";
   if(ObjectFind(0, nm) < 0)
     {
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, 172);
      ObjectSetString(0, nm, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, clrSilver);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, 10);
   int tot = g_wins + g_losses;
   string txt = (tot > 0)
                ? StringFormat("Closed: %dW %dL  (%.0f%% win rate)", g_wins, g_losses, (double)g_wins / tot * 100.0)
                : "Closed: 0W 0L";
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   //--- mirror into the indicator caption (always visible top-left) in case
   //    the label lands outside the visible area
   string cap = (tot > 0)
                ? StringFormat("LongShortPosition | %dW %dL (%.0f%%)", g_wins, g_losses, (double)g_wins / tot * 100.0)
                : "LongShortPosition";
   IndicatorSetString(INDICATOR_SHORTNAME, cap);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Nearest OHLC among bars bFrom..bTo to price pr                   |
//+------------------------------------------------------------------+
bool FindNearestOhlc(const int bFrom, const int bTo, const double pr,
                     double &bestD, double &best, int &bestBar)
  {
   bestD = DBL_MAX;
   best  = pr;
   bestBar = bFrom;
   bool found = false;
   for(int b = bFrom; b <= bTo; b++)
     {
      double cand[4];
      cand[0] = iClose(_Symbol, _Period, b);
      cand[1] = iOpen(_Symbol,  _Period, b);
      cand[2] = iHigh(_Symbol,  _Period, b);
      cand[3] = iLow(_Symbol,   _Period, b);
      for(int k = 0; k < 4; k++)
        {
         if(cand[k] == 0 || cand[k] == EMPTY_VALUE)
            continue;
         double d = MathAbs(pr - cand[k]);
         if(d < bestD)
           {
            bestD   = d;
            best    = cand[k];
            bestBar = b;
            found   = true;
           }
        }
     }
   return(found);
  }

//+------------------------------------------------------------------+
//| Snap a chart point to the nearest candle: searches OHLC of the   |
//| cursor bar and up to InpSnapBars neighbour bars on both sides;   |
//| snaps price to that OHLC and time to the owning bar's open.      |
//| preferOwn: try the cursor candle first (start-of-draw), fall     |
//| back to neighbours only if nothing close is on it.               |
//| ctrlDown disables snapping.                                      |
//+------------------------------------------------------------------+
void SnapCandle(const datetime t, const double pr, const bool ctrlDown,
                const bool preferOwn, datetime &ts, double &ps)
  {
   ts = t;
   ps = pr;
   if(!InpSnapCandle || ctrlDown)
      return;
   int bar = iBarShift(_Symbol, _Period, t);
   if(bar < 0)
      return;
   double thr = InpSnapDistPoints * _Point;

   double bd; double bp; int bb;
   if(preferOwn)
     {
      if(FindNearestOhlc(bar, bar, pr, bd, bp, bb) && bd <= thr)
        {
         ps = bp;
         datetime bt0 = iTime(_Symbol, _Period, bar);
         if(bt0 != 0)
            ts = bt0;
         return;
        }
     }
   int n = (int)MathMax(1, InpSnapBars);
   int bFrom = MathMax(0, bar - n);
   int bTo   = MathMin(iBars(_Symbol, _Period) - 1, bar + n);
   if(FindNearestOhlc(bFrom, bTo, pr, bd, bp, bb) && bd <= thr)
     {
      ps = bp;
      datetime bt = iTime(_Symbol, _Period, bb);
      if(bt != 0)
         ts = bt;
     }
  }
void MakeLine(const string nm, const datetime ta, const double pa,
              const datetime tb, const double pb, const bool sel)
  {
   if(ObjectFind(0, nm) < 0)
      ObjectCreate(0, nm, OBJ_TREND, 0, ta, pa, tb, pb);
   ObjectSetInteger(0, nm, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, nm, OBJPROP_RAY_LEFT, false);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, sel);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, nm, OBJPROP_BACK, false);
  }

void MakeRect(const string nm, const datetime ta, const double pa,
              const datetime tb, const double pb, const color c)
  {
   if(ObjectFind(0, nm) < 0)
      ObjectCreate(0, nm, OBJ_RECTANGLE, 0, ta, pa, tb, pb);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
   ObjectSetInteger(0, nm, OBJPROP_FILL, true);
   ObjectSetInteger(0, nm, OBJPROP_BACK, true);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
  }

void MakeLabel(const string nm, const datetime t, const double p,
               const color c, const string txt)
  {
   if(ObjectFind(0, nm) < 0)
      ObjectCreate(0, nm, OBJ_TEXT, 0, t, p);
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, InpFontSize);
   ObjectSetString(0, nm, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
  }

//+------------------------------------------------------------------+
//| Position sizing                                                  |
//+------------------------------------------------------------------+
double CalcLots(const LSP_Pos &p)
  {
   if(InpRiskAmount <= 0)
      return(0);
   double tickVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickVal <= 0 || tickSize <= 0)
      return(0);
   double perPrice = tickVal / tickSize;               // money per 1.0 price move, 1 lot
   double slDist   = MathAbs(p.entry - p.sl);
   if(slDist <= 0)
      return(0);
   return(InpRiskAmount / (slDist * perPrice));
  }

//+------------------------------------------------------------------+
//| Draw / update all objects of one position                        |
//| full=false: move geometry only (fast path for live drag),        |
//|             label texts are refreshed on the final full update   |
//+------------------------------------------------------------------+
void UpdatePos(LSP_Pos &p, const bool full = true)
  {
   string pf  = Pfx(p.id);
   color  bg  = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   double a   = (100.0 - MathMax(0, MathMin(95, InpFillTransp))) / 100.0;
   color  fillTP = BlendColor(InpColorTP, bg, a);
   color  fillSL = BlendColor(InpColorSL, bg, a);

   //--- boxes
   MakeRect(pf + "PF", p.t1, p.entry, p.t2, p.tp, fillTP);
   MakeRect(pf + "LF", p.t1, p.sl,    p.t2, p.entry, fillSL);
   ObjectMove(0, pf + "PF", 0, p.t1, MathMax(p.entry, p.tp));
   ObjectMove(0, pf + "PF", 1, p.t2, MathMin(p.entry, p.tp));
   ObjectMove(0, pf + "LF", 0, p.t1, MathMax(p.entry, p.sl));
   ObjectMove(0, pf + "LF", 1, p.t2, MathMin(p.entry, p.sl));

   //--- lines
   MakeLine(pf + "E", p.t1, p.entry, p.t2, p.entry, true);
   MakeLine(pf + "T", p.t1, p.tp,    p.t2, p.tp,    true);
   MakeLine(pf + "S", p.t1, p.sl,    p.t2, p.sl,    true);
   ObjectMove(0, pf + "E", 0, p.t1, p.entry);
   ObjectMove(0, pf + "E", 1, p.t2, p.entry);
   ObjectMove(0, pf + "T", 0, p.t1, p.tp);
   ObjectMove(0, pf + "T", 1, p.t2, p.tp);
   ObjectMove(0, pf + "S", 0, p.t1, p.sl);
   ObjectMove(0, pf + "S", 1, p.t2, p.sl);
   ObjectSetInteger(0, pf + "E", OBJPROP_COLOR, InpColorEntry);
   ObjectSetInteger(0, pf + "T", OBJPROP_COLOR, InpColorTP);
   ObjectSetInteger(0, pf + "S", OBJPROP_COLOR, InpColorSL);
   ObjectSetInteger(0, pf + "E", OBJPROP_WIDTH, InpLineWidth);
   ObjectSetInteger(0, pf + "T", OBJPROP_WIDTH, InpLineWidth);
   ObjectSetInteger(0, pf + "S", OBJPROP_WIDTH, InpLineWidth);
   //--- keep keyboard-selection highlight
   string hl = (p.id == g_selId) ? g_selTail : "";
   if(hl == "E") ObjectSetInteger(0, pf + "E", OBJPROP_WIDTH, InpLineWidth + 2);
   if(hl == "T") ObjectSetInteger(0, pf + "T", OBJPROP_WIDTH, InpLineWidth + 2);
   if(hl == "S") ObjectSetInteger(0, pf + "S", OBJPROP_WIDTH, InpLineWidth + 2);

   //--- live progress band (TradingView-style fill of TP/SL box toward price)
   double lp      = LastPrice();
   double bandA   = p.entry, bandB = p.entry;
   bool   profit  = true;
   int    pct     = 0;
   if(lp > 0)
     {
      ComputeProgress(p, lp, bandA, bandB, profit, pct);
      color pgCol = BlendColor(profit ? InpColorTP : InpColorSL, bg, MathMin(0.95, a * 1.7));
      MakeRect(pf + "PG", p.t1, MathMax(bandA, bandB), p.t2, MathMin(bandA, bandB), pgCol);
      ObjectMove(0, pf + "PG", 0, p.t1, MathMax(bandA, bandB));
      ObjectMove(0, pf + "PG", 1, p.t2, MathMin(bandA, bandB));
     }

   //--- labels
   if(full)
     {
      double tpPts  = (p.tp - p.entry) * p.dir / _Point;
      double slPts  = (p.entry - p.sl) * p.dir / _Point;
      double rr     = (slPts > 0) ? tpPts / slPts : 0;
      string dirTxt = (p.dir > 0) ? "LONG" : "SHORT";

      string lotsTxt = "";
      double lots    = CalcLots(p);
      if(lots > 0)
         lotsTxt = StringFormat(" | Lots %.2f", lots);

      string resTxt = "";
      if(p.result > 0)
         resTxt = " | WON";
      else
         if(p.result < 0)
            resTxt = " | LOST";

      MakeLabel(pf + "LE", p.t1, p.entry, InpColorEntry,
                StringFormat("%s %s @ %s%s%s", dirTxt, _Symbol, DoubleToString(p.entry, _Digits), lotsTxt, resTxt));
      MakeLabel(pf + "LT", p.t1, p.tp, InpColorTP,
                StringFormat("TP %s  (+%.0f points, R %.1f)", DoubleToString(p.tp, _Digits), tpPts, rr));
      MakeLabel(pf + "LS", p.t1, p.sl, InpColorSL,
                StringFormat("SL %s  (-%.0f points)", DoubleToString(p.sl, _Digits), slPts));

      //--- progress readout at the right edge of the band
      if(lp > 0)
        {
         double slDist = MathAbs(p.entry - p.sl);
         double rMult  = (slDist > 0) ? (lp - p.entry) * p.dir / slDist : 0;
         string prTxt  = (p.result > 0) ? "WIN" : (p.result < 0) ? "LOSS"
                            : StringFormat("%+.2fR  %d%% %s", rMult, pct, profit ? "to TP" : "to SL");
         MakeLabel(pf + "PR", p.t2, (bandA + bandB) / 2.0, profit ? InpColorTP : InpColorSL, prTxt);
         ObjectSetInteger(0, pf + "PR", OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
         ObjectMove(0, pf + "PR", 0, p.t2, (bandA + bandB) / 2.0);
        }
     }
   ObjectMove(0, pf + "LE", 0, p.t1, p.entry);
   ObjectMove(0, pf + "LT", 0, p.t1, p.tp);
   ObjectMove(0, pf + "LS", 0, p.t1, p.sl);
   //--- keep the anchor points glued to the selected line while shown
   if(g_dotsId == p.id)
      PositionDots(p);
  }

//+------------------------------------------------------------------+
//| Create / delete                                                  |
//+------------------------------------------------------------------+
int CreatePos(const datetime t, const double price, const int dir)
  {
   if(ArraySize(g_pos) >= InpMaxPositions)
     {
      Alert("LongShortPosition: max positions (", InpMaxPositions, ") reached");
      return(0);
     }
   LSP_Pos p;
   p.id     = g_nextId++;
   p.dir    = dir;
   p.t1     = t;
   p.t2     = (datetime)((long)t + (long)InpBoxBars * PeriodSeconds());
   p.entry  = price;
   p.result = 0;
   p.prevLp = LastPrice();
   double dist = InpDefaultDistPoints * _Point;
   double rr   = MathMax(0.1, InpDefaultRR);
   p.tp    = price + dir * dist;
   p.sl    = price - dir * dist / rr;

   int n = ArraySize(g_pos);
   ArrayResize(g_pos, n + 1);
   g_pos[n] = p;
   UpdatePos(g_pos[n]);
   ChartRedraw();
   return(p.id);
  }

void DeletePos(const int id)
  {
   if(id == g_dragId)
      g_dragId = 0;
   if(id == g_selId)
     {
      g_selId   = 0;
      g_selTail = "";
     }
   if(id == g_panelId)
      HidePanel();
   if(id == g_dotsId)
      HideDots();
   ObjectsDeleteAll(0, Pfx(id), -1, -1);
   for(int i = 0; i < ArraySize(g_pos); i++)
      if(g_pos[i].id == id)
        {
         if(g_pos[i].result != 0)
            SetResult(i, 0);          // un-count + remove signature
         ArrayRemove(g_pos, i, 1);
         break;
        }
   ChartRedraw();
  }

void ClearAll()
  {
   g_selId   = 0;
   g_selTail = "";
   g_dragId  = 0;
   g_wins    = 0;
   g_losses  = 0;
   ArrayResize(g_counted, 0);
   HidePanel();
   HideDots();
   for(int i = ArraySize(g_pos) - 1; i >= 0; i--)
      ObjectsDeleteAll(0, Pfx(g_pos[i].id), -1, -1);
   ArrayResize(g_pos, 0);
   UpdateStats();
   SaveStats();
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Toolbar buttons                                                  |
//+------------------------------------------------------------------+
void MakeButton(const string nm, const int x, const int y, const string txt, const color bg)
  {
   if(ObjectFind(0, nm) < 0)
      ObjectCreate(0, nm, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, nm, OBJPROP_XSIZE, 80);
   ObjectSetInteger(0, nm, OBJPROP_YSIZE, 24);
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   ObjectSetString(0, nm, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, nm, OBJPROP_BORDER_COLOR, clrDimGray);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nm, OBJPROP_STATE, false);
  }

void UpdateButtons()
  {
   //--- corner = right-upper: XDISTANCE = from right chart edge to the object's
   //    LEFT side, object extends rightward. Size=80 -> keep xd >= 90 to stay inside.
   //    visual order left->right: LONG, SHORT, CLEAR
   MakeButton(BTN_LONG,  262, 10, "LONG",  (g_mode == 1)  ? clrForestGreen : clrDimGray);
   MakeButton(BTN_SHORT, 176, 10, "SHORT", (g_mode == -1) ? clrFireBrick   : clrDimGray);
   MakeButton(BTN_CLEAR, 90,  10, "CLEAR", clrDarkSlateGray);
   //--- while armed, disable chart panning so mouse drag draws instead of scrolls
   ChartSetInteger(0, CHART_MOUSE_SCROLL, (g_mode == 0));
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Is a chart pixel coordinate inside the toolbar button strip?     |
//+------------------------------------------------------------------+
bool InButtonArea(const int x, const int y)
  {
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   if(y > 200)   // buttons + edit + panel live in the top strip
      return(false);
   string btns[7] = { BTN_LONG, BTN_SHORT, BTN_CLEAR,
                      "LSPB_PV1", "LSPB_PV2", "LSPB_POK", "LSPB_PCL" };
   for(int i = 0; i < 7; i++)
     {
      if(ObjectFind(0, btns[i]) < 0)
         continue;
      int bx = (int)ObjectGetInteger(0, btns[i], OBJPROP_XDISTANCE);
      int by = (int)ObjectGetInteger(0, btns[i], OBJPROP_YDISTANCE);
      int sx = (int)ObjectGetInteger(0, btns[i], OBJPROP_XSIZE);
      int sy = (int)ObjectGetInteger(0, btns[i], OBJPROP_YSIZE);
      int left  = cw - bx;            // CORNER_RIGHT_UPPER: left edge sits at (width - xd)
      int right = left + sx;
      if(x >= left && x <= right && y >= by && y <= by + sy)
         return(true);
     }
   return(false);
  }

//+------------------------------------------------------------------+
//| Drag handling                                                    |
//+------------------------------------------------------------------+
//--- snap a dragged price to a neighbour candle OHLC (around the mouse)
double SnapDragPrice(const double pr, const datetime tref)
  {
   if(!InpSnapCandle || g_ctrlDown)
      return(pr);
   int cbar = g_mouseValid ? iBarShift(_Symbol, _Period, g_mouseT)
                           : iBarShift(_Symbol, _Period, tref);
   if(cbar < 0)
      return(pr);
   int n     = (int)MathMax(1, InpSnapBars);
   int bFrom = MathMax(0, cbar - n);
   int bTo   = MathMin(iBars(_Symbol, _Period) - 1, cbar + n);
   double bd, bp;
   int    bb;
   if(FindNearestOhlc(bFrom, bTo, pr, bd, bp, bb) &&
      bd <= InpSnapDistPoints * _Point)
      return(bp);
   return(pr);
  }

void HandleDrag(const string name)
  {
   int id = IdFromName(name);
   if(id < 0)
      return;
   int len = StringLen(name);
   string tail = StringSubstr(name, len - 1);
   if(tail == "1" || tail == "2" || tail == "3")
     {
      HandleAnchorDrag(id, name, tail);   // dragged one of the 3 anchor points
      return;
     }
   if(tail != "E" && tail != "T" && tail != "S")
      return;

   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      if(g_pos[i].id != id)
         continue;
      LSP_Pos p = g_pos[i];
      double newPrice = ObjectGetDouble(0, name, OBJPROP_PRICE, 0);
      datetime newT1  = (datetime)ObjectGetInteger(0, name, OBJPROP_TIME, 0);
      datetime newT2  = (datetime)ObjectGetInteger(0, name, OBJPROP_TIME, 1);
      newPrice = SnapDragPrice(newPrice, (datetime)newT1);
      p.t1 = newT1;
      p.t2 = newT2;
      if(tail == "E")
        {
         double delta = newPrice - p.entry;
         p.entry += delta;
         p.tp    += delta;
         p.sl    += delta;
        }
      else
         if(tail == "T")
           {
            //--- anchor: profit side can never cross below entry (long) / above entry (short)
            p.tp = (p.dir > 0) ? MathMax(newPrice, p.entry + _Point)
                               : MathMin(newPrice, p.entry - _Point);
           }
         else
           {
            //--- anchor: SL must stay on the risk side of the entry
            p.sl = (p.dir > 0) ? MathMin(newPrice, p.entry - _Point)
                               : MathMax(newPrice, p.entry + _Point);
           }
      g_pos[i] = p;
      ResolvePosition(i);
      bool full = TextDue();
      if(!full)
         g_textPending = p.id;
      UpdatePos(g_pos[i], full);
      break;
     }
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Move / resize the position through one of its anchor points:     |
//| 1 = start, 2 = middle, 3 = end; dragged to time t / price pr.    |
//| Vertical motion shifts the anchored line (entry moves the whole  |
//| box); horizontal motion resizes (ends) or slides (middle) it     |
//+------------------------------------------------------------------+
void ApplyAnchor(const int idx, const datetime t, const double pr)
  {
   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      if(g_pos[i].id != g_dotsId)
         continue;
      LSP_Pos  p    = g_pos[i];
      double   npr  = SnapDragPrice(pr, t);
      datetime nt   = t;
      int      nbar = iBarShift(_Symbol, _Period, nt);
      if(nbar >= 0)                      // box edges follow bar opens
        {
         datetime bt = iTime(_Symbol, _Period, nbar);
         if(bt != 0)
            nt = bt;
        }
      string tl = (g_selTail == "E" || g_selTail == "T" || g_selTail == "S")
                  ? g_selTail : "E";
      if(tl == "E")
        {
         double delta = npr - p.entry;
         p.entry += delta;
         p.tp    += delta;
         p.sl    += delta;
        }
      else
         if(tl == "T")
            p.tp = (p.dir > 0) ? MathMax(npr, p.entry + _Point)
                               : MathMin(npr, p.entry - _Point);
         else
            p.sl = (p.dir > 0) ? MathMin(npr, p.entry - _Point)
                               : MathMax(npr, p.entry + _Point);
      if((long)nt > 0)
        {
         if(idx == 1 && nt < p.t2)
            p.t1 = nt;
         else
            if(idx == 3 && nt > p.t1)
               p.t2 = nt;
            else
               if(idx == 2)
                 {
                  long mid = ((long)p.t1 + (long)p.t2) / 2;
                  if(MathAbs((long)nt - mid) >= PeriodSeconds() / 2)
                    {
                     long w = (long)p.t2 - (long)p.t1;
                     p.t1 = (datetime)((long)nt - w / 2);
                     p.t2 = (datetime)((long)p.t1 + w);
                    }
                 }
        }
      g_pos[i] = p;
      ResolvePosition(i);
      //--- 30fps: geometry every event, label texts rebuilt max 30/sec
      bool full = TextDue();
      if(!full)
         g_textPending = p.id;
      UpdatePos(g_pos[i], full);
      ChartRedraw();
      return;
     }
  }

//--- is the pixel (mx,my) on one of the 3 anchor points? -> idx 1..3
bool AnchorNear(const int mx, const int my, int &idx)
  {
   idx = 0;
   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      if(g_pos[i].id != g_dotsId)
         continue;
      LSP_Pos p   = g_pos[i];
      string  tl  = (g_selTail == "E" || g_selTail == "T" || g_selTail == "S")
                    ? g_selTail : "E";
      double  pr  = (tl == "T") ? p.tp : (tl == "S") ? p.sl : p.entry;
      int     x1 = 0, y1 = 0, x2 = 0, y2 = 0, sc = 0;
      if(!ChartTimePriceToXY(0, sc, p.t1, pr, x1, y1) ||
         !ChartTimePriceToXY(0, sc, p.t2, pr, x2, y2))
         return(false);
      int xs[3] = { x1, (x1 + x2) / 2, x2 };
      for(int k = 0; k < 3; k++)
         if(MathAbs(mx - xs[k]) <= 9 && MathAbs(my - y1) <= 9)
           {
            idx = k + 1;
            return(true);
           }
      return(false);
     }
   return(false);
  }

//--- fallback: MT5 delivered a native drag event for an anchor point
void HandleAnchorDrag(const int id, const string name, const string tail)
  {
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   if(g_dotsId != id)
     {
      ObjectDelete(0, name);             // stale anchor from a previous selection
      ChartRedraw();
      return;
     }
   if(g_anchorIdx == 0 && g_mouseValid)  // live mouse-move drag did not run: apply now
      ApplyAnchor((int)StringToInteger(tail), g_mouseT, g_mouseP);
  }

//+------------------------------------------------------------------+
//| 3 anchor points on the selected line (start / middle / end),     |
//| shown after double-click; they are draggable handles that move   |
//| or resize the position like TradingView anchors                  |
//+------------------------------------------------------------------+
void PositionDots(const LSP_Pos &p)
  {
   string tl = (p.id == g_selId) ? g_selTail : "E";
   if(tl != "E" && tl != "T" && tl != "S")
      tl = "E";
   double pr = (tl == "T") ? p.tp : (tl == "S") ? p.sl : p.entry;
   color  hc = (tl == "T") ? InpColorTP : (tl == "S") ? InpColorSL : InpColorEntry;

   int x1 = 0, y1 = 0, x2 = 0, y2 = 0;
   int sc = 0;
   if(!ChartTimePriceToXY(0, sc, p.t1, pr, x1, y1) ||
      !ChartTimePriceToXY(0, sc, p.t2, pr, x2, y2))
      return;
   int xs[3] = { x1, (x1 + x2) / 2, x2 };
   string nm[3] = { Pfx(p.id) + "D1", Pfx(p.id) + "D2", Pfx(p.id) + "D3" };
   for(int i = 0; i < 3; i++)
     {
      if(ObjectFind(0, nm[i]) < 0)
         ObjectCreate(0, nm[i], OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm[i], OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm[i], OBJPROP_XDISTANCE, xs[i] - 4);
      ObjectSetInteger(0, nm[i], OBJPROP_YDISTANCE, y1 - 4);
      ObjectSetInteger(0, nm[i], OBJPROP_XSIZE, 8);
      ObjectSetInteger(0, nm[i], OBJPROP_YSIZE, 8);
      ObjectSetInteger(0, nm[i], OBJPROP_BGCOLOR, clrWhite);
      ObjectSetInteger(0, nm[i], OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, nm[i], OBJPROP_COLOR, hc);
      ObjectSetInteger(0, nm[i], OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, nm[i], OBJPROP_BACK, false);
      ObjectSetInteger(0, nm[i], OBJPROP_SELECTABLE, true);   // grab to move the line
      ObjectSetInteger(0, nm[i], OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, nm[i], OBJPROP_ZORDER, 7);
     }
  }

void ShowDots(const int id)
  {
   if(id <= 0)
      return;
   if(g_dotsId != id)
      HideDots();              // selection moved: clear the old handle
   for(int i = 0; i < ArraySize(g_pos); i++)
      if(g_pos[i].id == id)
        {
         g_dotsId = id;
         PositionDots(g_pos[i]);
         ChartRedraw();
         return;
        }
  }

void HideDots()
  {
   g_anchorIdx = 0;
   if(g_anchorHover)              // restore panning if it was suppressed for hover
     {
      g_anchorHover = false;
      if(g_mode == 0)
         ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
     }
   if(g_dotsId <= 0)
      return;
   string nm = Pfx(g_dotsId) + "D";
   ObjectDelete(0, nm);
   ObjectDelete(0, nm + "1");
   ObjectDelete(0, nm + "2");
   ObjectDelete(0, nm + "3");
   g_dotsId = 0;
  }

//--- reposition the handle (pixel-anchored: must follow scroll/zoom)
void UpdateDots()
  {
   if(g_dotsId <= 0)
      return;
   for(int i = 0; i < ArraySize(g_pos); i++)
      if(g_pos[i].id == g_dotsId)
        {
         PositionDots(g_pos[i]);
         return;
        }
   HideDots();                 // position is gone
  }

//+------------------------------------------------------------------+
//| Double-click panel: SL points + R ratio form                     |
//+------------------------------------------------------------------+
void MakePanelEdit(const string nm, const int xd, const int y, const string val)
  {
   if(ObjectFind(0, nm) < 0)
      ObjectCreate(0, nm, OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, xd);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, nm, OBJPROP_XSIZE, 90);
   ObjectSetInteger(0, nm, OBJPROP_YSIZE, 22);
   ObjectSetString(0, nm, OBJPROP_TEXT, val);
   ObjectSetString(0, nm, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, clrBlack);
   ObjectSetInteger(0, nm, OBJPROP_BORDER_COLOR, clrGray);
   ObjectSetInteger(0, nm, OBJPROP_ALIGN, ALIGN_CENTER);
   ObjectSetInteger(0, nm, OBJPROP_READONLY, false);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
  }

void MakePanelLabel(const string nm, const int xd, const int y, const string txt)
  {
   if(ObjectFind(0, nm) < 0)
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, xd);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   ObjectSetString(0, nm, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clrSilver);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
  }

void MakePanelButton(const string nm, const int xd, const int y, const string txt, const color bg)
  {
   if(ObjectFind(0, nm) < 0)
      ObjectCreate(0, nm, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, xd);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, nm, OBJPROP_XSIZE, 80);
   ObjectSetInteger(0, nm, OBJPROP_YSIZE, 22);
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   ObjectSetString(0, nm, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, nm, OBJPROP_BORDER_COLOR, clrDimGray);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nm, OBJPROP_STATE, false);
  }

void ShowPanel(const int id)
  {
   //--- the 3 anchor points appear together with the panel (double-click select)
   ShowDots(id);
   //--- already showing this position: do nothing (prevents delete/recreate flicker)
   if(g_panelOpen && g_panelId == id)
      return;
   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      if(g_pos[i].id != id)
         continue;
      LSP_Pos p = g_pos[i];
      double slPts = MathAbs(p.entry - p.sl) / _Point;
      double slD   = MathAbs(p.entry - p.sl);
      double rr    = (slD > 0) ? MathAbs(p.tp - p.entry) / slD : InpDefaultRR;
      g_panelOpen = true;
      g_panelId   = id;
      //--- move panel objects from off-screen into place and fill values
      ObjectSetString(0, "LSPB_PTL", OBJPROP_TEXT, StringFormat("Position %d (%s)", id, p.dir > 0 ? "LONG" : "SHORT"));
      ObjectSetInteger(0, "LSPB_PTL", OBJPROP_XDISTANCE, 110);
      ObjectSetInteger(0, "LSPB_PL1", OBJPROP_XDISTANCE, 110);
      ObjectSetInteger(0, "LSPB_PV1", OBJPROP_XDISTANCE, 100);
      ObjectSetString(0, "LSPB_PV1", OBJPROP_TEXT, DoubleToString(slPts, 0));
      ObjectSetInteger(0, "LSPB_PL2", OBJPROP_XDISTANCE, 110);
      ObjectSetInteger(0, "LSPB_PV2", OBJPROP_XDISTANCE, 100);
      ObjectSetString(0, "LSPB_PV2", OBJPROP_TEXT, DoubleToString(rr, 1));
      ObjectSetInteger(0, "LSPB_POK", OBJPROP_XDISTANCE, 100);
      ObjectSetInteger(0, "LSPB_PCL", OBJPROP_XDISTANCE, 190);
      ChartRedraw();
      return;
     }
  }

void HidePanel()
  {
   //--- park objects off-screen instead of deleting them (no flicker,
   //    no object-delete event storms)
   string names[7] = { "LSPB_PTL", "LSPB_PL1", "LSPB_PL2", "LSPB_PV1", "LSPB_PV2", "LSPB_POK", "LSPB_PCL" };
   for(int i = 0; i < 7; i++)
      if(ObjectFind(0, names[i]) >= 0)
         ObjectSetInteger(0, names[i], OBJPROP_XDISTANCE, 100000);
   g_panelOpen = false;
   g_panelId   = 0;
  }

void CreatePanelObjects()
  {
   MakePanelLabel("LSPB_PTL", 100000, 68, "");
   MakePanelLabel("LSPB_PL1", 100000, 94, "SL points:");
   MakePanelLabel("LSPB_PL2", 100000, 120, "Risk ratio:");
   MakePanelEdit("LSPB_PV1", 100000, 90, "");
   MakePanelEdit("LSPB_PV2", 100000, 116, "");
   MakePanelButton("LSPB_POK", 100000, 144, "SET", clrForestGreen);
   MakePanelButton("LSPB_PCL", 100000, 144, "CLOSE", clrDarkSlateGray);
  }

void ApplyPanel()
  {
   if(!g_panelOpen || g_panelId <= 0)
      return;
   double pts = StringToDouble(ObjectGetString(0, "LSPB_PV1", OBJPROP_TEXT));
   double rr  = StringToDouble(ObjectGetString(0, "LSPB_PV2", OBJPROP_TEXT));
   if(pts <= 0 || rr <= 0)
     {
      Alert("LongShortPosition: SL points and R ratio must be > 0");
      return;
     }
   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      if(g_pos[i].id != g_panelId)
         continue;
      LSP_Pos p = g_pos[i];
      double slDist = pts * _Point;
      p.sl = p.entry - p.dir * slDist;
      p.tp = p.entry + p.dir * slDist * rr;
      g_pos[i] = p;
      ResolvePosition(i);
      UpdatePos(g_pos[i], true);
      SelectPos(p.id, "S");
      ChartRedraw();
      break;
     }
  }

//+------------------------------------------------------------------+
//| Selection for keyboard adjustment                                |
//+------------------------------------------------------------------+
void SetLineWidths(const int id, const string hl)
  {
   string pf = Pfx(id);
   ObjectSetInteger(0, pf + "E", OBJPROP_WIDTH, (hl == "E") ? InpLineWidth + 2 : InpLineWidth);
   ObjectSetInteger(0, pf + "T", OBJPROP_WIDTH, (hl == "T") ? InpLineWidth + 2 : InpLineWidth);
   ObjectSetInteger(0, pf + "S", OBJPROP_WIDTH, (hl == "S") ? InpLineWidth + 2 : InpLineWidth);
  }

void SelectPos(const int id, const string tail)
  {
   if(g_selId > 0)
      SetLineWidths(g_selId, "");
   g_selId   = id;
   g_selTail = tail;
   SetLineWidths(id, tail);
   ShowDots(id);          // 3 anchor points on the selected line
   ChartRedraw();
  }

void DeselectPos()
  {
   if(g_selId > 0)
      SetLineWidths(g_selId, "");
   g_selId   = 0;
   g_selTail = "";
   HideDots();
  }

//+------------------------------------------------------------------+
//| Move the selected line by dPrice; TP re-scales to keep R:R       |
//+------------------------------------------------------------------+
void AdjustSelected(const double dPrice)
  {
   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      if(g_pos[i].id != g_selId)
         continue;
      LSP_Pos p = g_pos[i];
      if(g_selTail == "E")
        {
         p.entry += dPrice;
         p.tp    += dPrice;
         p.sl    += dPrice;
        }
      else
         if(g_selTail == "T")
           {
            double newTp = p.tp + dPrice;
            if((p.dir > 0 && newTp >= p.entry + _Point) ||
               (p.dir < 0 && newTp <= p.entry - _Point))
               p.tp = newTp;                 // SL untouched, R changes
           }
           else                              // "S"
           {
            double newSl = p.sl + dPrice;
            if((p.dir > 0 && newSl <= p.entry - _Point) ||
               (p.dir < 0 && newSl >= p.entry + _Point))
              {
               double oldSlDist = MathAbs(p.entry - p.sl);
               double rr = (oldSlDist > 0) ? MathAbs(p.tp - p.entry) / oldSlDist : MathMax(0.1, InpDefaultRR);
               p.sl = newSl;
               p.tp = p.entry + p.dir * MathAbs(newSl - p.entry) * rr;   // keep R:R
              }
           }
      g_pos[i] = p;
      ResolvePosition(i);
      UpdatePos(g_pos[i], true);
      ChartRedraw();
      break;
     }
  }

//+------------------------------------------------------------------+
//| Does price x legally belong to the selected line?                |
//+------------------------------------------------------------------+
bool TailOK(const string tail, const LSP_Pos &p, const double x)
  {
   if(tail == "E")
      return(true);
   if(tail == "T")
      return((p.dir > 0) ? x >= p.entry + _Point : x <= p.entry - _Point);
   return((p.dir > 0) ? x <= p.entry - _Point : x >= p.entry + _Point);
  }

//+------------------------------------------------------------------+
//| Arrow Up/Down: snap selected line to nearest candle OHLC within  |
//| the box's bar range (neighbouring candles), direction = dir.     |
//| Falls back to InpStepPoints when no candidate exists.            |
//+------------------------------------------------------------------+
void SnapSelectedToCandle(const int dir)
  {
   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      if(g_pos[i].id != g_selId)
         continue;
      LSP_Pos p = g_pos[i];
      string  tail = g_selTail;
      double  cur  = (tail == "E") ? p.entry : (tail == "T") ? p.tp : p.sl;

      int bFirst = iBarShift(_Symbol, _Period, (datetime)p.t2); // newest bar of box
      int bLast  = iBarShift(_Symbol, _Period, (datetime)p.t1); // oldest bar of box
      if(bFirst < 0)
         bFirst = 0;
      if(bLast < 0)
         bLast = iBars(_Symbol, _Period) - 1;
      //--- extend the search beyond the box into neighbouring candles
      int nSn   = (int)MathMax(1, InpSnapBars);
      bFirst = MathMax(0, bFirst - nSn);
      bLast  = MathMin(iBars(_Symbol, _Period) - 1, bLast + nSn);

      double best = 0;
      bool   found = false;
      for(int b = bFirst; b <= bLast; b++)
        {
         double cand[4];
         cand[0] = iClose(_Symbol, _Period, b);
         cand[1] = iOpen(_Symbol,  _Period, b);
         cand[2] = iHigh(_Symbol,  _Period, b);
         cand[3] = iLow(_Symbol,   _Period, b);
         for(int k = 0; k < 4; k++)
           {
            double x = cand[k];
            if(x == 0 || x == EMPTY_VALUE || !TailOK(tail, p, x))
               continue;
            if(dir > 0)   // nearest ABOVE current
              {
               if(x <= cur)
                  continue;
               if(!found || x < best)
                 { best = x; found = true; }
              }
            else          // nearest BELOW current
              {
               if(x >= cur)
                  continue;
               if(!found || x > best)
                 { best = x; found = true; }
              }
           }
        }

      if(!found)
        {
         AdjustSelected(dir * InpStepPoints * _Point);
         return;
        }

      if(tail == "E")
         AdjustSelected(best - cur);
      else
         if(tail == "T")
           {
            p.tp = best;
            g_pos[i] = p;
            ResolvePosition(i);
            UpdatePos(g_pos[i], true);
            ChartRedraw();
           }
         else
           {
            double oldSlDist = MathAbs(p.entry - p.sl);
            double rr = (oldSlDist > 0) ? MathAbs(p.tp - p.entry) / oldSlDist
                                        : MathMax(0.1, InpDefaultRR);
            p.sl = best;
            p.tp = p.entry + p.dir * MathAbs(best - p.entry) * rr;
            g_pos[i] = p;
            ResolvePosition(i);
            UpdatePos(g_pos[i], true);
            ChartRedraw();
           }
      return;
     }
  }

//+------------------------------------------------------------------+
//| Arrow Left/Right: shift whole box by one bar, entry snaps to     |
//| that candle's open time (price levels unchanged)                 |
//+------------------------------------------------------------------+
void MoveBoxHorizontal(const int dir)
  {
   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      if(g_pos[i].id != g_selId)
         continue;
      LSP_Pos p = g_pos[i];
      int bar = iBarShift(_Symbol, _Period, (datetime)p.t1);
      if(bar < 0)
         bar = iBars(_Symbol, _Period) - 1;
      int idx = bar - dir;                 // right(+1) = one newer bar = lower index
      if(idx < 0)
         idx = 0;
      int maxIdx = iBars(_Symbol, _Period) - 1;
      if(idx > maxIdx)
         idx = maxIdx;
      datetime nt = iTime(_Symbol, _Period, idx);
      if(nt == 0)
         return;
      long w = (long)p.t2 - (long)p.t1;
      p.t1 = nt;                           // middle/entry line now sits on candle open
      p.t2 = (datetime)((long)nt + w);
      g_pos[i] = p;
      ResolvePosition(i);
      UpdatePos(g_pos[i], true);
      ChartRedraw();
      return;
     }
  }

//+------------------------------------------------------------------+
//| Double-click on chart: hit-test position lines, open panel       |
//+------------------------------------------------------------------+
void TryOpenPanelAt(const int mx, const int my)
  {
   double bestDist = DBL_MAX;
   int    bestId   = 0;
   string bestTail = "E";
   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      LSP_Pos p = g_pos[i];
      datetime t = 0;
      double   pr = 0;
      int      sc = 0;
      if(!ChartXYToTimePrice(0, mx, my, sc, t, pr))
         continue;
      if(t < p.t1 || t > p.t2)     // click outside box time range
         continue;
      double prices[3] = { p.entry, p.tp, p.sl };
      string tails[3]  = { "E", "T", "S" };
      for(int k = 0; k < 3; k++)
        {
         int px = 0, py = 0;
         if(!ChartTimePriceToXY(0, 0, p.t1, prices[k], px, py))
            continue;
         if(MathAbs(py - my) <= 5)   // within 5 px of the line
           {
            SelectPos(p.id, tails[k]);
            ShowPanel(p.id);
            return;
           }
        }
      //--- anywhere inside the profit/risk area: remember nearest line
      double top = MathMax(p.entry, MathMax(p.tp, p.sl));
      double bot = MathMin(p.entry, MathMin(p.tp, p.sl));
      if(pr <= top && pr >= bot)
        {
         for(int k = 0; k < 3; k++)
           {
            double d = MathAbs(pr - prices[k]);
            if(d < bestDist)
              {
               bestDist = d;
               bestId   = p.id;
               bestTail = tails[k];
              }
           }
        }
     }
   if(bestId > 0)                   // no exact line hit: select the nearest one
     {
      SelectPos(bestId, bestTail);
      ShowPanel(bestId);
     }
  }

//+------------------------------------------------------------------+
//| Double-click detection / panel buttons / selection               |
//+------------------------------------------------------------------+
void HandleChartClick(const int mx, const int my)
  {
   uint now = GetTickCount();
   bool dbl = (g_lastClickMs != 0 && (int)(now - g_lastClickMs) < 400 &&
               MathAbs(mx - g_lastClickX) <= 6 && MathAbs(my - g_lastClickY) <= 6);
   g_lastClickMs = now;
   g_lastClickX  = mx;
   g_lastClickY  = my;
   if(dbl && !InButtonArea(mx, my))
      TryOpenPanelAt(mx, my);
  }

//+------------------------------------------------------------------+
//| Rebuild positions from chart objects (survives TF switch/reload) |
//+------------------------------------------------------------------+
void RebuildFromChart()
  {
   long chartId = ChartID();
   ArrayResize(g_pos, 0);
   g_dotsId      = 0;
   g_anchorIdx   = 0;
   g_anchorHover = false;
   g_editFocus   = false;
   //--- stale anchor-point objects are session-only (pixel-anchored, would
   //    sit at wrong coordinates after the reload) -> drop them
   for(int i = ObjectsTotal(chartId, 0, -1) - 1; i >= 0; i--)
     {
      string nm = ObjectName(chartId, i, 0, -1);
      if(IdFromName(nm) > 0 && StringFind(nm, "_D") > 3)
         ObjectDelete(chartId, nm);
     }
   int total = ObjectsTotal(chartId, 0, -1);
   for(int i = 0; i < total; i++)
     {
      string nm = ObjectName(chartId, i, 0, -1);
      int id = IdFromName(nm);
      if(id <= 0)
         continue;
      if(StringSubstr(nm, StringLen(nm) - 1) != "E")         // reconstruct from entry line
         continue;
      if((ENUM_OBJECT)ObjectGetInteger(chartId, nm, OBJPROP_TYPE) != OBJ_TREND)
         continue;
      string pf = Pfx(id);
      if(ObjectFind(chartId, pf + "T") < 0 || ObjectFind(chartId, pf + "S") < 0)
         continue;

      LSP_Pos p;
      p.id     = id;
      p.t1     = (datetime)ObjectGetInteger(chartId, nm, OBJPROP_TIME, 0);
      p.t2     = (datetime)ObjectGetInteger(chartId, nm, OBJPROP_TIME, 1);
      p.entry  = ObjectGetDouble(chartId, nm, OBJPROP_PRICE, 0);
      p.tp     = ObjectGetDouble(chartId, pf + "T", OBJPROP_PRICE, 0);
      p.sl     = ObjectGetDouble(chartId, pf + "S", OBJPROP_PRICE, 0);
      p.dir    = (p.tp >= p.entry) ? 1 : -1;
      p.result = 0;
      string le = ObjectGetString(chartId, pf + "LE", OBJPROP_TEXT);
      if(StringFind(le, "WON") >= 0)
         p.result = 1;
      else
         if(StringFind(le, "LOST") >= 0)
            p.result = -1;
      //--- adopted boxes are never live-counted (they belong to earlier
      //    sessions); they only resolve if the user explicitly edits them
      p.prevLp = 0;

      int n = ArraySize(g_pos);
      ArrayResize(g_pos, n + 1);
      g_pos[n] = p;
      if(id >= g_nextId)
         g_nextId = id + 1;
     }

   //--- re-sync objects for the new timeframe; do NOT re-count adopted
   //    positions (they were already counted in their original session)
   for(int i = 0; i < ArraySize(g_pos); i++)
     {
      AlignEndToHit(i);
      UpdatePos(g_pos[i], true);
     }
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Init / Deinit                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpDefaultDistPoints < 1 || InpBoxBars < 1 || InpMaxPositions < 1)
      return(INIT_PARAMETERS_INCORRECT);
   //--- enable chart events this indicator needs (mouse moves and object deletes
   //    are NOT sent to indicators by default)
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);
   ChartSetInteger(0, CHART_EVENT_OBJECT_DELETE, true);
   IndicatorSetString(INDICATOR_SHORTNAME, "LongShortPosition");
   LoadStats();
   RebuildFromChart();
   UpdateButtons();
   CreatePanelObjects();
   HidePanel();
   UpdateStats();
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
   //--- on timeframe / input changes the indicator is re-initialized:
   //    keep the drawings, RebuildFromChart() re-adopts them in OnInit
   if(reason == REASON_CHARTCHANGE || reason == REASON_PARAMETERS || reason == REASON_ACCOUNT)
     {
      ChartRedraw();
      return;
     }
   ObjectsDeleteAll(0, "LSP_",  -1, -1);
   ObjectsDeleteAll(0, "LSPB_", -1, -1);
   ChartRedraw();
  }

int OnCalculate(const int rates_total, const int prev_calculated,
                const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
  {
   UpdateProgressAll();
   return(rates_total);
  }

//+------------------------------------------------------------------+
//| Chart events                                                     |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   //--- toolbar buttons
   if(id == CHARTEVENT_OBJECT_CLICK)
     {
      if(sparam == BTN_LONG)
        {
         g_mode = (g_mode == 1) ? 0 : 1;
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         UpdateButtons();
         return;
        }
      if(sparam == BTN_SHORT)
        {
         g_mode = (g_mode == -1) ? 0 : -1;
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         UpdateButtons();
         return;
        }
      if(sparam == BTN_CLEAR)
        {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         ClearAll();
         return;
        }
      if(sparam == "LSPB_POK")
        {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         ApplyPanel();
         return;
        }
      if(sparam == "LSPB_PCL")
        {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         HidePanel();
         return;
        }
      //--- focus went into an edit field: keyboard Delete must not remove
      //    the position while the user is typing
      if(sparam == "LSPB_PV1" || sparam == "LSPB_PV2")
        {
         g_editFocus = true;
         return;
        }
      //--- clicked a position line -> select AND open the editor panel
      //    (MT5 does not reliably deliver the 2nd click of a double-click on
      //     an object, so single-click opening is the dependable behavior)
      int cid = IdFromName(sparam);
      if(cid > 0)
        {
         string ct = StringSubstr(sparam, StringLen(sparam) - 1);
         if(ct == "E" || ct == "T" || ct == "S")
           {
            ObjectSetInteger(0, sparam, OBJPROP_SELECTED, false);
            SelectPos(cid, ct);
            ShowPanel(cid);
           }
         else
            if(ct == "1" || ct == "2" || ct == "3")   // clicked an anchor point
               ObjectSetInteger(0, sparam, OBJPROP_SELECTED, false);
        }
      return;
     }

   //--- left an edit field: keyboard Delete targets the chart again
   if(id == CHARTEVENT_OBJECT_ENDEDIT)
     {
      g_editFocus = false;
      return;
     }

   //--- plain chart click: also feeds double-click detection
   if(id == CHARTEVENT_CLICK && g_mode == 0 && g_dragId == 0)
     {
      HandleChartClick((int)lparam, (int)dparam);
      return;
     }

   //--- fallback: plain click (works even if drag events don't arrive)
   if(id == CHARTEVENT_CLICK && g_mode != 0 && g_dragId == 0)
     {
      if(InButtonArea((int)lparam, (int)dparam))   // the click was on a toolbar button
         return;
      datetime t = 0;
      double   pr = 0;
      int      sc = 0;
      if(ChartXYToTimePrice(0, (int)lparam, (int)dparam, sc, t, pr) && pr > 0)
        {
         datetime ts;
         double   ps;
         SnapCandle(t, pr, g_ctrlDown, true, ts, ps);
         int nid = CreatePos(ts, ps, g_mode);
         if(nid > 0 && ArraySize(g_pos) > 0)
           {
            for(int i = 0; i < ArraySize(g_pos); i++)
               if(g_pos[i].id == nid)
                 {
                  ResolvePosition(i);
                  UpdatePos(g_pos[i], true);
                  break;
                 }
           }
         g_mode = 0;
         UpdateButtons();
        }
      return;
     }

   //--- drag-to-draw: press starts, move reshapes, release finishes
   if(id == CHARTEVENT_MOUSE_MOVE)
     {
      long flags = (long)sparam;              // bit 1 = left mouse button state
      bool down  = (flags & 1) != 0;
      datetime t = 0;
      double   pr = 0;
      int      sc = 0;
      bool  okPos = ChartXYToTimePrice(0, (int)lparam, (int)dparam, sc, t, pr) && pr > 0;
      if(okPos)
        {
         g_mouseT = t;
         g_mouseP = pr;
         g_mouseValid = true;
        }
      //--- anchor-point drag, driven from mouse events: hovering an anchor
      //    disables chart panning up-front (otherwise the terminal starts a
      //    scroll on the press), the press grabs it, the line follows the
      //    cursor and the handles stay glued to that line
      if(g_dotsId > 0 && g_mode == 0 && g_dragId == 0 && okPos)
        {
         if(down && !g_prevDown && g_anchorIdx == 0 &&
            !InButtonArea((int)lparam, (int)dparam))
           {
            int aidx = 0;
            if(AnchorNear((int)lparam, (int)dparam, aidx))
              {
               g_anchorIdx = aidx;
               ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
              }
           }
         if(g_anchorIdx > 0)
           {
            ApplyAnchor(g_anchorIdx, t, pr);
            if(!down)
              {
               g_anchorIdx   = 0;
               g_lastClickMs = 0;   // release must not pair as a double-click
              }
           }
         else
            if(!down)
              {
               int  hidx = 0;
               bool near = AnchorNear((int)lparam, (int)dparam, hidx);
               if(near != g_anchorHover)
                 {
                  g_anchorHover = near;
                  ChartSetInteger(0, CHART_MOUSE_SCROLL, !near);
                 }
              }
        }
      g_prevDown = down;
      //--- follow scroll/zoom while idle (pixel-anchored objects)
      if(g_dotsId > 0 && !down && g_anchorIdx == 0)
         UpdateDots();

      //--- true double-click (bit 2 = double click flag arrives with the press)
      if(down && (flags & 2) != 0 && g_mode == 0 && g_dragId == 0 &&
         !InButtonArea((int)lparam, (int)dparam))
         TryOpenPanelAt((int)lparam, (int)dparam);

      //--- snap to nearest candle OHLC / bar open; hold Ctrl to disable
      bool ctrl = g_ctrlDown || (flags & 16) != 0 || (flags & 8) != 0;

      if(g_mode != 0 && g_dragId == 0 && down && okPos &&
         !InButtonArea((int)lparam, (int)dparam))
        {
         //--- mouse pressed on the chart with an armed mode: start preview;
         //     prefer the candle under the cursor so the start matches the click
         datetime ts;
         double   ps;
         SnapCandle(t, pr, ctrl, true, ts, ps);
         g_dragId = CreatePos(ts, ps, g_mode);
         return;
        }
      if(g_dragId > 0)
        {
         if(!down)
           {
            //--- release: finish drawing, resolve past outcome, refresh texts
            for(int i = 0; i < ArraySize(g_pos); i++)
               if(g_pos[i].id == g_dragId)
                 {
                  ResolvePosition(i);
                  UpdatePos(g_pos[i], true);
                  break;
                 }
            g_dragId = 0;
            g_mode   = 0;
            UpdateButtons();
            return;
           }
         if(!okPos)
            return;
         //--- snap live position (full neighbour search while shaping)
         {
          datetime ts;
          double   ps;
          SnapCandle(t, pr, ctrl, false, ts, ps);
          t = ts;
          pr = ps;
         }
         //--- live-reshape the preview: y sets SL (risk side), x sets box width,
         //--- TP follows from InpDefaultRR
         for(int i = 0; i < ArraySize(g_pos); i++)
           {
            if(g_pos[i].id != g_dragId)
               continue;
            LSP_Pos p = g_pos[i];
            double  slPrice = (p.dir > 0) ? MathMin(pr, p.entry - _Point)
                                          : MathMax(pr, p.entry + _Point);
            if(MathAbs(slPrice - p.entry) >= _Point)
              {
               double rr = MathMax(0.1, InpDefaultRR);
               p.sl = slPrice;
               p.tp = p.entry + p.dir * MathAbs(slPrice - p.entry) * rr;
              }
            if(t > p.t1)
               p.t2 = t;
            g_pos[i] = p;
            //--- 30fps: geometry moves every event, texts rebuild at max 30/sec
            bool full = TextDue();
            if(!full)
               g_textPending = p.id;
            UpdatePos(g_pos[i], full);
            ChartRedraw();   // repaint immediately, don't wait for next tick
            break;
           }
         return;
        }

      //--- any button release (including line drags): flush throttled text
      if(!down && g_textPending > 0)
        {
         for(int i = 0; i < ArraySize(g_pos); i++)
            if(g_pos[i].id == g_textPending)
              {
               UpdatePos(g_pos[i], true);
               break;
              }
         g_textPending = 0;
         ChartRedraw();
         return;
        }
      return;
     }

   //--- line dragged
   if(id == CHARTEVENT_OBJECT_DRAG)
     {
      HandleDrag(sparam);
      return;
     }

   //--- user deleted one object -> remove whole position
   if(id == CHARTEVENT_OBJECT_DELETE)
     {
      int pid = IdFromName(sparam);
      if(pid > 0)
         DeletePos(pid);
      return;
     }

   //--- chart scrolled/rescaled: reposition the pixel-anchored handle
   if(id == CHARTEVENT_CHART_CHANGE)
     {
      if(g_dotsId > 0)
        {
         UpdateDots();
         ChartRedraw();
        }
      return;
     }

   //--- keyboard
   if(id == CHARTEVENT_KEYDOWN)
     {
      //--- track real Ctrl state (17=VK_CONTROL, 164=VK_LCONTROL, 165=VK_RCONTROL)
      if(lparam == 17 || lparam == 164 || lparam == 165)
        {
         g_ctrlDown = true;
         return;
        }
      //--- ESC: cancel arming / remove in-progress preview / deselect
      if(lparam == 27)
        {
         if(g_dragId > 0)
           {
            DeletePos(g_dragId);
            g_dragId = 0;
           }
         DeselectPos();
         HidePanel();
         g_mode = 0;
         UpdateButtons();
         return;
        }
      //--- DELETE: remove the whole selected position (the one with anchor points)
      if(lparam == 46)
        {
         if(!g_editFocus && g_selId > 0)
           {
            DeletePos(g_selId);
            HidePanel();
           }
         return;
        }
      if(g_selId > 0)
        {
         if(lparam == 38)      { SnapSelectedToCandle(+1); return; }  // Up:   snap line to nearest candle OHLC above
         if(lparam == 40)      { SnapSelectedToCandle(-1); return; }  // Down: snap line to nearest candle OHLC below
         if(lparam == 33)      { AdjustSelected( (double)InpStepBigPoints * _Point); return; } // PageUp
         if(lparam == 34)      { AdjustSelected(-(double)InpStepBigPoints * _Point); return; } // PageDown
         if(lparam == 37)      { MoveBoxHorizontal(-1); return; }     // Left: shift box one bar left
         if(lparam == 39)      { MoveBoxHorizontal(+1); return; }     // Right: shift box one bar right
         if(lparam == 13)      { ShowPanel(g_selId); return; }        // Enter: open SL/RR panel
         return;
        }
      return;
     }

   //--- Ctrl released
   if(id == CHARTEVENT_KEYUP)
     {
      if(lparam == 17 || lparam == 164 || lparam == 165)
         g_ctrlDown = false;
      return;
     }
  }
//+------------------------------------------------------------------+
