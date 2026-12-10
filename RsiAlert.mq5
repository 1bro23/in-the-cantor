//+------------------------------------------------------------------+
//|                                                     RsiAlert.mq5 |
//|  Standalone RSI cross alert:                                     |
//|    - popup / sound / mobile push                                 |
//|    - overbought/oversold level crosses                           |
//|    - RSI crossing its smoothed moving average (signal line)      |
//|    - fires once per cross, on closed bar only (no repaint)       |
//|    - draws a vertical line at the alerted bar (optional)         |
//|    - optional: alert only when the bar is inside an active       |
//|      TradingTimeZones zone (detected via its chart objects)      |
//+------------------------------------------------------------------+
#property copyright "RsiAlert"
#property version   "1.20"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

input group "=== RSI ==="
input int                InpRsiPeriod = 14;          // RSI period
input ENUM_APPLIED_PRICE InpRsiPrice  = PRICE_CLOSE; // RSI applied price
input double             InpRsiUpper  = 70.0;        // Overbought level (alert on cross up)
input double             InpRsiLower  = 30.0;        // Oversold level (alert on cross down)

input group "=== RSI signal MA ==="
input bool           InpMaAlert   = true;          // Alert on RSI crossing its moving average
input int            InpMaPeriod  = 14;            // MA period (computed on RSI values)
input ENUM_MA_METHOD InpMaMethod  = MODE_SMMA;     // MA method (SMMA = smoothed)
input double         InpMaLevel   = 50.0;          // Cross-up only when RSI < level; cross-down only when RSI > level (0 = off)

input group "=== Alert ==="
input bool   InpAlertPopup     = true;            // Popup alert (Alert())
input bool   InpAlertSound     = true;            // Play sound
input string InpAlertSoundFile = "alert.wav";     // Sound file (in MQL5\\Sounds)
input bool   InpAlertPush      = false;           // Send to mobile (SendNotification)

input group "=== Vertical line on alert ==="
input bool            InpDrawVLine  = true;             // Draw vertical line at the alerted bar
input color           InpColorUp    = clrDodgerBlue;    // Line color: cross UP (buy)
input color           InpColorDown  = clrOrangeRed;     // Line color: cross DOWN (sell)
input ENUM_LINE_STYLE InpLineStyle  = STYLE_SOLID;      // Line style
input int             InpLineWidth  = 1;                // Line width
input int             InpMaxLines   = 200;              // Max lines kept on chart (0 = no limit)
input bool            InpClearLines = true;             // Remove our lines when indicator is removed

input group "=== Time zone filter (optional) ==="
input bool   InpOnlyInZone     = false;           // Alert only when bar is inside an active zone
input string InpZonePrefix     = "TZzone_F";      // Zone rectangle object prefix (TradingTimeZones uses TZzone_F)

//--- object name prefix for the alert vertical lines
#define LINE_PREFIX  "RsiAlert_L_"

//--- state
int      g_rsiHandle    = INVALID_HANDLE;
int      g_maHandle     = INVALID_HANDLE;
datetime g_lastAlertBar = 0;

//+------------------------------------------------------------------+
//| Is the given server time inside any drawn TradingTimeZones zone?  |
//+------------------------------------------------------------------+
bool InActiveZone(const datetime t)
  {
   long chartId = ChartID();
   int total = ObjectsTotal(chartId, 0, -1);
   for(int i = 0; i < total; i++)
     {
      string name = ObjectName(chartId, i, 0, -1);
      if(StringFind(name, InpZonePrefix) != 0)
         continue;
      if((ENUM_OBJECT)ObjectGetInteger(chartId, name, OBJPROP_TYPE) != OBJ_RECTANGLE)
         continue;
      datetime t1 = (datetime)ObjectGetInteger(chartId, name, OBJPROP_TIME, 0);
      datetime t2 = (datetime)ObjectGetInteger(chartId, name, OBJPROP_TIME, 1);
      if(t >= t1 && t <= t2)
         return(true);
     }
   return(false);
  }

//+------------------------------------------------------------------+
//| Method label for the alert text (e.g. "SMMA")                    |
//+------------------------------------------------------------------+
string MaMethodName()
  {
   switch(InpMaMethod)
     {
      case MODE_EMA:  return("EMA");
      case MODE_SMMA: return("SMMA");
      case MODE_LWMA: return("LWMA");
      default:        return("SMA");
     }
  }

void AppendMsg(string &msg, const string add)
  {
   if(msg == "")
      msg = add;
   else
      msg += "\n" + add;
  }

//+------------------------------------------------------------------+
//| Drop the oldest RsiAlert lines once we exceed InpMaxLines        |
//+------------------------------------------------------------------+
void TrimAlertLines()
  {
   if(InpMaxLines <= 0)
      return;
   long chartId = ChartID();
   string  names[];
   datetime times[];
   int cnt = 0;
   int total = ObjectsTotal(chartId, 0, -1);
   for(int i = 0; i < total; i++)
     {
      string name = ObjectName(chartId, i, 0, -1);
      if(StringFind(name, LINE_PREFIX) != 0)
         continue;
      ArrayResize(names, cnt + 1);
      ArrayResize(times, cnt + 1);
      names[cnt] = name;
      times[cnt] = (datetime)ObjectGetInteger(chartId, name, OBJPROP_TIME, 0);
      cnt++;
     }
   int excess = cnt - InpMaxLines;
   if(excess <= 0)
      return;
   //--- delete the `excess` oldest lines (linear selection, a few hundred items at most)
   for(int k = 0; k < cnt && excess > 0; k++)
     {
      int minIdx = -1;
      for(int j = 0; j < cnt; j++)
         if(times[j] > 0 && (minIdx < 0 || times[j] < times[minIdx]))
            minIdx = j;
      if(minIdx < 0)
         break;
      ObjectDelete(chartId, names[minIdx]);
      times[minIdx] = 0;
      excess--;
     }
  }

//+------------------------------------------------------------------+
//| Draw the vertical line at the alerted (closed) bar               |
//| dir: +1 = cross up (buy), -1 = cross down (sell)                 |
//+------------------------------------------------------------------+
void DrawAlertLine(const datetime barTime, const int dir)
  {
   if(!InpDrawVLine)
      return;
   string name = LINE_PREFIX + IntegerToString((long)barTime);
   if(ObjectFind(0, name) >= 0)          // one line per bar
      return;
   if(!ObjectCreate(0, name, OBJ_VLINE, 0, barTime, 0))
      return;
   ObjectSetInteger(0, name, OBJPROP_COLOR, dir < 0 ? InpColorDown : InpColorUp);
   ObjectSetInteger(0, name, OBJPROP_STYLE, InpLineStyle);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, InpLineWidth);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);        // behind candles
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);      // not in the object list
   TrimAlertLines();
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| RSI cross alerts on the last closed bar                          |
//+------------------------------------------------------------------+
void CheckRsiAlert(const datetime barTime0)
  {
   if(barTime0 == g_lastAlertBar)   // once per bar
      return;
   double buf[];
   if(CopyBuffer(g_rsiHandle, 0, 1, 2, buf) < 2)   // buf[0]=shift2(prev), buf[1]=shift1(closed)
      return;
   double prev = buf[0];
   double cur  = buf[1];
   if(prev == EMPTY_VALUE || cur == EMPTY_VALUE)
      return;

   datetime closedBar = (datetime)((long)barTime0 - PeriodSeconds());  // the just-closed bar
   string   barStr    = TimeToString(closedBar, TIME_DATE | TIME_MINUTES);
   string   msg       = "";
   int      dir       = 0;   // +1 = cross up (buy), -1 = cross down (sell)
   if(prev < InpRsiUpper && cur >= InpRsiUpper)
     {
      AppendMsg(msg, StringFormat("RsiAlert: RSI %s crossed ABOVE %.0f -> %.1f (bar %s)",
                                  _Symbol, InpRsiUpper, cur, barStr));
      dir = 1;
     }
   else
      if(prev > InpRsiLower && cur <= InpRsiLower)
        {
         AppendMsg(msg, StringFormat("RsiAlert: RSI %s crossed BELOW %.0f -> %.1f (bar %s)",
                                     _Symbol, InpRsiLower, cur, barStr));
         dir = -1;
        }

   //--- RSI crossing its smoothed moving average (signal-line cross),
   //    filtered by the midline: cross-up only below InpMaLevel, cross-down
   //    only above it (early momentum-turn confirmation)
   if(InpMaAlert && g_maHandle != INVALID_HANDLE)
     {
      double mbuf[];
      if(CopyBuffer(g_maHandle, 0, 1, 2, mbuf) >= 2 &&
         mbuf[0] != EMPTY_VALUE && mbuf[1] != EMPTY_VALUE)
        {
         string maTxt = StringFormat("%d %s of RSI", InpMaPeriod, MaMethodName());
         bool   okUp   = (InpMaLevel <= 0 || cur < InpMaLevel);
         bool   okDown = (InpMaLevel <= 0 || cur > InpMaLevel);
         if(prev <= mbuf[0] && cur > mbuf[1] && okUp)
           {
            AppendMsg(msg, StringFormat("RsiAlert: RSI %s crossed ABOVE its %s (below %.0f) -> RSI %.1f / MA %.1f (bar %s)",
                                        _Symbol, maTxt, InpMaLevel, cur, mbuf[1], barStr));
            if(dir == 0)
               dir = 1;
           }
         else
            if(prev >= mbuf[0] && cur < mbuf[1] && okDown)
              {
               AppendMsg(msg, StringFormat("RsiAlert: RSI %s crossed BELOW its %s (above %.0f) -> RSI %.1f / MA %.1f (bar %s)",
                                           _Symbol, maTxt, InpMaLevel, cur, mbuf[1], barStr));
               if(dir == 0)
                  dir = -1;
              }
        }
     }
   if(msg == "")
      return;

   if(InpOnlyInZone && !InActiveZone(closedBar))
      return;

   g_lastAlertBar = barTime0;
   DrawAlertLine(closedBar, dir);
   if(InpAlertPopup)
      Alert(msg);
   if(InpAlertSound)
      PlaySound(InpAlertSoundFile);
   if(InpAlertPush)
      SendNotification(msg);
  }

//+------------------------------------------------------------------+
//| Custom indicator initialization function                          |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpRsiPeriod < 1)
     {
      Print("RsiAlert: RSI period must be >= 1");
      return(INIT_PARAMETERS_INCORRECT);
     }
   g_rsiHandle = iRSI(_Symbol, _Period, InpRsiPeriod, InpRsiPrice);
   if(g_rsiHandle == INVALID_HANDLE)
     {
      Print("RsiAlert: failed to create RSI handle");
      return(INIT_FAILED);
     }
   if(InpMaAlert)
     {
      if(InpMaPeriod < 1)
        {
         Print("RsiAlert: MA period must be >= 1");
         return(INIT_PARAMETERS_INCORRECT);
        }
      //--- MA computed on the RSI values: the last parameter takes the
      //    handle of the source indicator (documented iMA behavior)
      g_maHandle = iMA(_Symbol, _Period, InpMaPeriod, 0, InpMaMethod, g_rsiHandle);
      if(g_maHandle == INVALID_HANDLE)
        {
         Print("RsiAlert: failed to create RSI-MA handle");
         return(INIT_FAILED);
        }
     }
   string cap = InpMaAlert
                ? StringFormat("RsiAlert (RSI %d + MA %d %s)", InpRsiPeriod, InpMaPeriod, MaMethodName())
                : StringFormat("RsiAlert (RSI %d)", InpRsiPeriod);
   IndicatorSetString(INDICATOR_SHORTNAME, cap);
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Deinitialization                                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(InpClearLines)
      ObjectsDeleteAll(ChartID(), LINE_PREFIX);
   if(g_maHandle != INVALID_HANDLE)
     {
      IndicatorRelease(g_maHandle);
      g_maHandle = INVALID_HANDLE;
     }
   if(g_rsiHandle != INVALID_HANDLE)
     {
      IndicatorRelease(g_rsiHandle);
      g_rsiHandle = INVALID_HANDLE;
     }
  }

//+------------------------------------------------------------------+
//| Custom indicator iteration function                               |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
  {
   if(rates_total < 3)
      return(0);
   static datetime lastBarTime = 0;
   if(time[rates_total - 1] != lastBarTime)
     {
      lastBarTime = time[rates_total - 1];
      CheckRsiAlert(lastBarTime);
     }
   return(rates_total);
  }
//+------------------------------------------------------------------+
