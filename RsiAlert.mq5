//+------------------------------------------------------------------+
//|                                                     RsiAlert.mq5 |
//|  Standalone RSI cross alert:                                     |
//|    - popup / sound / mobile push                                 |
//|    - overbought/oversold level crosses                           |
//|    - RSI crossing its smoothed moving average (signal line)      |
//|    - fires once per cross, on closed bar only (no repaint)       |
//|    - optional: alert only when the bar is inside an active       |
//|      TradingTimeZones zone (detected via its chart objects)      |
//+------------------------------------------------------------------+
#property copyright "RsiAlert"
#property version   "1.10"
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

input group "=== Time zone filter (optional) ==="
input bool   InpOnlyInZone     = false;           // Alert only when bar is inside an active zone
input string InpZonePrefix     = "TZzone_F";      // Zone rectangle object prefix (TradingTimeZones uses TZzone_F)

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
   if(prev < InpRsiUpper && cur >= InpRsiUpper)
      AppendMsg(msg, StringFormat("RsiAlert: RSI %s crossed ABOVE %.0f -> %.1f (bar %s)",
                                  _Symbol, InpRsiUpper, cur, barStr));
   else
      if(prev > InpRsiLower && cur <= InpRsiLower)
         AppendMsg(msg, StringFormat("RsiAlert: RSI %s crossed BELOW %.0f -> %.1f (bar %s)",
                                     _Symbol, InpRsiLower, cur, barStr));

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
            AppendMsg(msg, StringFormat("RsiAlert: RSI %s crossed ABOVE its %s (below %.0f) -> RSI %.1f / MA %.1f (bar %s)",
                                        _Symbol, maTxt, InpMaLevel, cur, mbuf[1], barStr));
         else
            if(prev >= mbuf[0] && cur < mbuf[1] && okDown)
               AppendMsg(msg, StringFormat("RsiAlert: RSI %s crossed BELOW its %s (above %.0f) -> RSI %.1f / MA %.1f (bar %s)",
                                           _Symbol, maTxt, InpMaLevel, cur, mbuf[1], barStr));
        }
     }
   if(msg == "")
      return;

   if(InpOnlyInZone && !InActiveZone(closedBar))
      return;

   g_lastAlertBar = barTime0;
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
