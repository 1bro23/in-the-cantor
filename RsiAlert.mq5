//+------------------------------------------------------------------+
//|                                                     RsiAlert.mq5 |
//|  Standalone RSI overbought/oversold cross alert:                 |
//|    - popup / sound / mobile push                                 |
//|    - fires once per cross, on closed bar only (no repaint)       |
//|    - optional: alert only when the bar is inside an active       |
//|      TradingTimeZones zone (detected via its chart objects)      |
//+------------------------------------------------------------------+
#property copyright "RsiAlert"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

input group "=== RSI ==="
input int                InpRsiPeriod = 14;          // RSI period
input ENUM_APPLIED_PRICE InpRsiPrice  = PRICE_CLOSE; // RSI applied price
input double             InpRsiUpper  = 70.0;        // Overbought level (alert on cross up)
input double             InpRsiLower  = 30.0;        // Oversold level (alert on cross down)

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
//| RSI cross alert on the last closed bar                            |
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
   string msg = "";
   if(prev < InpRsiUpper && cur >= InpRsiUpper)
      msg = StringFormat("RsiAlert: RSI %s crossed ABOVE %.0f -> %.1f (bar %s)",
                         _Symbol, InpRsiUpper, cur, TimeToString(closedBar, TIME_DATE | TIME_MINUTES));
   else
      if(prev > InpRsiLower && cur <= InpRsiLower)
         msg = StringFormat("RsiAlert: RSI %s crossed BELOW %.0f -> %.1f (bar %s)",
                            _Symbol, InpRsiLower, cur, TimeToString(closedBar, TIME_DATE | TIME_MINUTES));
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
   IndicatorSetString(INDICATOR_SHORTNAME, "RsiAlert");
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Deinitialization                                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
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
