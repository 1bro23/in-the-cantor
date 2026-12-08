//+------------------------------------------------------------------+
//|                                             TradingTimeZones.mq5 |
//|  Draw configurable trading sessions/time zones on the chart:     |
//|    - From/To time per zone                                       |
//|    - Multiple zones (up to 8)                                    |
//|    - Repeat: Daily / Weekly / Bi-Weekly / Monthly / Every N days |
//|    - Visualized by two vertical lines + transparent fill         |
//|    - Custom color & transparency per zone                        |
//+------------------------------------------------------------------+
#property copyright "TradingTimeZones"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

//--- repeat modes
enum ENUM_TZ_REPEAT
  {
   TZ_REPEAT_DAILY    = 0,  // Daily
   TZ_REPEAT_WEEKLY   = 1,  // Weekly (by days of week)
   TZ_REPEAT_BIWEEKLY = 2,  // Bi-Weekly (by days of week, every 2 weeks)
   TZ_REPEAT_MONTHLY  = 3,  // Monthly (by day of month)
   TZ_REPEAT_EVERY_N  = 4   // Every N days
  };

//+------------------------------------------------------------------+
//| Global settings                                                  |
//+------------------------------------------------------------------+
input group "=== Global ==="
input int      InpYourGmt        = 7;      // Your timezone (GMT+N) - zone times are in this TZ
input bool     InpAutoServerTz   = true;   // Auto-detect broker/server timezone offset
input int      InpServerGmt      = 2;      // Server timezone (GMT+N) - used when auto-detect is off
input bool     InpShowFill       = true;   // Show zone fill (transparent rectangle)
input bool     InpShowLines      = true;   // Show boundary vertical lines
input bool     InpShowLabels     = true;   // Show zone name labels
input uchar    InpLineStyle      = STYLE_DOT; // Line style (0=solid,1=dash,2=dot,3=dashdot)
input int      InpLineWidth      = 1;      // Line width (1..5)
input int      InpLabelFontSize  = 8;      // Label font size
input int      InpExtraBars      = 20;     // Extra bars drawn beyond visible range

//+------------------------------------------------------------------+
//| Zone 1                                                           |
//+------------------------------------------------------------------+
input group "=== Zone 1 ==="
input bool              InpUse1      = true;             // Enable zone
input string            InpName1     = "Asia Session";   // Zone name
input string            InpFrom1     = "01:00";          // From time (HH:MM, your TZ)
input string            InpTo1       = "09:00";          // To time   (HH:MM, your TZ, <From = crosses midnight)
input ENUM_TZ_REPEAT    InpRepeat1   = TZ_REPEAT_WEEKLY; // Repeat mode
input string            InpDays1     = "Mon,Tue,Wed,Thu,Fri"; // Days of week (Weekly/Bi-Weekly)
input int               InpDom1      = 1;                // Day of month (Monthly)
input int               InpEveryN1   = 3;                // Every N days (Every N)
input color             InpColor1    = clrOrange;        // Zone color
input int               InpTransp1   = 85;               // Transparency % (0..95)

input group "=== Zone 2 ==="
input bool              InpUse2      = false;
input string            InpName2     = "London Session";
input string            InpFrom2     = "08:00";
input string            InpTo2       = "12:00";
input ENUM_TZ_REPEAT    InpRepeat2   = TZ_REPEAT_WEEKLY;
input string            InpDays2     = "Mon,Tue,Wed,Thu,Fri";
input int               InpDom2      = 1;
input int               InpEveryN2   = 3;
input color             InpColor2    = clrDodgerBlue;
input int               InpTransp2   = 85;

input group "=== Zone 3 ==="
input bool              InpUse3      = false;
input string            InpName3     = "New York Session";
input string            InpFrom3     = "13:00";
input string            InpTo3       = "17:00";
input ENUM_TZ_REPEAT    InpRepeat3   = TZ_REPEAT_WEEKLY;
input string            InpDays3     = "Mon,Tue,Wed,Thu,Fri";
input int               InpDom3      = 1;
input int               InpEveryN3   = 3;
input color             InpColor3    = clrLime;
input int               InpTransp3   = 85;

input group "=== Zone 4 ==="
input bool              InpUse4      = false;
input string            InpName4     = "Zone 4";
input string            InpFrom4     = "00:00";
input string            InpTo4       = "00:00";
input ENUM_TZ_REPEAT    InpRepeat4   = TZ_REPEAT_DAILY;
input string            InpDays4     = "Mon,Tue,Wed,Thu,Fri,Sat,Sun";
input int               InpDom4      = 1;
input int               InpEveryN4   = 3;
input color             InpColor4    = clrMagenta;
input int               InpTransp4   = 85;

input group "=== Zone 5 ==="
input bool              InpUse5      = false;
input string            InpName5     = "Zone 5";
input string            InpFrom5     = "00:00";
input string            InpTo5       = "00:00";
input ENUM_TZ_REPEAT    InpRepeat5   = TZ_REPEAT_DAILY;
input string            InpDays5     = "Mon,Tue,Wed,Thu,Fri,Sat,Sun";
input int               InpDom5      = 1;
input int               InpEveryN5   = 3;
input color             InpColor5    = clrGold;
input int               InpTransp5   = 85;

input group "=== Zone 6 ==="
input bool              InpUse6      = false;
input string            InpName6     = "Zone 6";
input string            InpFrom6     = "00:00";
input string            InpTo6       = "00:00";
input ENUM_TZ_REPEAT    InpRepeat6   = TZ_REPEAT_DAILY;
input string            InpDays6     = "Mon,Tue,Wed,Thu,Fri,Sat,Sun";
input int               InpDom6      = 1;
input int               InpEveryN6   = 3;
input color             InpColor6    = clrTeal;
input int               InpTransp6   = 85;

input group "=== Zone 7 ==="
input bool              InpUse7      = false;
input string            InpName7     = "Zone 7";
input string            InpFrom7     = "00:00";
input string            InpTo7       = "00:00";
input ENUM_TZ_REPEAT    InpRepeat7   = TZ_REPEAT_DAILY;
input string            InpDays7     = "Mon,Tue,Wed,Thu,Fri,Sat,Sun";
input int               InpDom7      = 1;
input int               InpEveryN7   = 3;
input color             InpColor7    = clrCrimson;
input int               InpTransp7   = 85;

input group "=== Zone 8 ==="
input bool              InpUse8      = false;
input string            InpName8     = "Zone 8";
input string            InpFrom8     = "00:00";
input string            InpTo8       = "00:00";
input ENUM_TZ_REPEAT    InpRepeat8   = TZ_REPEAT_DAILY;
input string            InpDays8     = "Mon,Tue,Wed,Thu,Fri,Sat,Sun";
input int               InpDom8      = 1;
input int               InpEveryN8   = 3;
input color             InpColor8    = clrMediumSeaGreen;
input int               InpTransp8   = 85;

//+------------------------------------------------------------------+
//| Zone config structure                                            |
//+------------------------------------------------------------------+
struct ZoneCfg
  {
   string            name;
   int               fromMin;    // minutes from 00:00
   int               toMin;      // minutes from 00:00
   ENUM_TZ_REPEAT    repeat;
   int               daysMask;   // bit 0=Mon .. bit 6=Sun
   int               dayOfMonth;
   int               everyN;
   color             col;
   int               trans;      // % transparency
  };

ZoneCfg   g_zones[];
datetime  g_lastBarTime   = 0;
uint      g_lastChartMove = 0;
string    g_objPrefix     = "TZzone_";

const int MAX_ZONES = 8;

//+------------------------------------------------------------------+
//| Parse "HH:MM" or "HH:MM:SS" to minutes; returns false on error   |
//+------------------------------------------------------------------+
bool ParseClock(const string s, int &minutes)
  {
   string parts[];
   int n = StringSplit(s, ':', parts);
   if(n < 1 || n > 3)
      return(false);
   int hh = (int)StringToInteger(parts[0]);
   int mm = (n >= 2) ? (int)StringToInteger(parts[1]) : 0;
   if(hh < 0 || hh > 23 || mm < 0 || mm > 59)
      return(false);
   minutes = hh * 60 + mm;
   return(true);
  }

//+------------------------------------------------------------------+
//| Parse "Mon,Tue,..." or "1,2,.." (1=Mon .. 7=Sun) to bit mask     |
//+------------------------------------------------------------------+
bool ParseDays(const string s, int &mask)
  {
   mask = 0;
   string parts[];
   int n = StringSplit(s, ',', parts);
   bool any = false;
   for(int i = 0; i < n; i++)
     {
      string t = parts[i];
      StringTrimLeft(t);
      StringTrimRight(t);
      if(StringLen(t) == 0)
         continue;
      string u = t;
      StringToUpper(u);
      int bit = -1;
      if(StringLen(u) == 1 && u >= "1" && u <= "7")
         bit = (int)StringToInteger(u) - 1;
      else
         if(StringFind(u, "MON") == 0) bit = 0;
         else
            if(StringFind(u, "TUE") == 0) bit = 1;
            else
               if(StringFind(u, "WED") == 0) bit = 2;
               else
                  if(StringFind(u, "THU") == 0) bit = 3;
                  else
                     if(StringFind(u, "FRI") == 0) bit = 4;
                     else
                        if(StringFind(u, "SAT") == 0) bit = 5;
                        else
                           if(StringFind(u, "SUN") == 0) bit = 6;
      if(bit < 0 || bit > 6)
        {
         PrintFormat("TradingTimeZones: bad day token '%s' in '%s'", t, s);
         return(false);
        }
      mask |= (1 << bit);
      any = true;
     }
   return(any);
  }

//+------------------------------------------------------------------+
//| Add a zone from input values (validates)                          |
//+------------------------------------------------------------------+
bool AddZone(const bool use, const string name, const string from, const string to,
             const ENUM_TZ_REPEAT rep, const string days, const int dom,
             const int everyN, const color col, const int transp)
  {
   if(!use)
      return(true);
   if(ArraySize(g_zones) >= MAX_ZONES)
     {
      Print("TradingTimeZones: max ", MAX_ZONES, " zones reached, zone '", name, "' ignored");
      return(true);
     }
   int fm = 0, tm = 0;
   if(!ParseClock(from, fm))
     {
      PrintFormat("TradingTimeZones: zone '%s' bad From time '%s'", name, from);
      return(false);
     }
   if(!ParseClock(to, tm))
     {
      PrintFormat("TradingTimeZones: zone '%s' bad To time '%s'", name, to);
      return(false);
     }
   int mask = 0;
   if(rep == TZ_REPEAT_WEEKLY || rep == TZ_REPEAT_BIWEEKLY)
     {
      if(!ParseDays(days, mask) || mask == 0)
        {
         PrintFormat("TradingTimeZones: zone '%s' bad days list '%s'", name, days);
         return(false);
        }
     }
   if(rep == TZ_REPEAT_MONTHLY && (dom < 1 || dom > 31))
     {
      PrintFormat("TradingTimeZones: zone '%s' day-of-month out of range: %d", name, dom);
      return(false);
     }
   if(rep == TZ_REPEAT_EVERY_N && everyN < 1)
     {
      PrintFormat("TradingTimeZones: zone '%s' EveryN must be >= 1", name);
      return(false);
     }

   int idx = ArraySize(g_zones);
   ArrayResize(g_zones, idx + 1);
   g_zones[idx].name       = name;
   g_zones[idx].fromMin    = fm;
   g_zones[idx].toMin      = tm;
   g_zones[idx].repeat     = rep;
   g_zones[idx].daysMask   = mask;
   g_zones[idx].dayOfMonth = dom;
   g_zones[idx].everyN     = everyN;
   g_zones[idx].col        = col;
   g_zones[idx].trans      = (int)MathMax(0, MathMin(95, transp));
   return(true);
  }

//+------------------------------------------------------------------+
//| Blend zone color with chart background to fake transparency      |
//+------------------------------------------------------------------+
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
//| Convert user TZ times to server seconds offset                    |
//+------------------------------------------------------------------+
long GetShiftSeconds()
  {
   int serverGmt = InpServerGmt;
   if(InpAutoServerTz)
     {
      datetime srv = TimeCurrent();
      datetime gmt = TimeGMT();
      if(srv > 0 && gmt > 0)
         serverGmt = (int)MathRound((double)(srv - gmt) / 3600.0);
     }
   return((long)(serverGmt - InpYourGmt) * 3600);
  }

//+------------------------------------------------------------------+
//| Start-of-server-day for a given datetime                          |
//+------------------------------------------------------------------+
datetime DayStart(const datetime t)
  {
   MqlDateTime dt;
   TimeToStruct(t, dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   return(StructToTime(dt));
  }

//+------------------------------------------------------------------+
//| Does the zone repeat on this server-day?                          |
//+------------------------------------------------------------------+
bool MatchesDay(const ZoneCfg &z, const datetime dayStartT)
  {
   MqlDateTime dt;
   TimeToStruct(dayStartT, dt);
   switch(z.repeat)
     {
      case TZ_REPEAT_DAILY:
         return(true);
      case TZ_REPEAT_WEEKLY:
        {
         int bit = (dt.day_of_week == 0) ? 6 : (dt.day_of_week - 1); // 0=Mon..6=Sun
         return((z.daysMask & (1 << bit)) != 0);
        }
      case TZ_REPEAT_BIWEEKLY:
        {
         int bit = (dt.day_of_week == 0) ? 6 : (dt.day_of_week - 1);
         if((z.daysMask & (1 << bit)) == 0)
            return(false);
         long week = (long)(dayStartT / 86400) / 7;
         return((week % 2) == 0);
        }
      case TZ_REPEAT_MONTHLY:
         return(dt.day == z.dayOfMonth);
      case TZ_REPEAT_EVERY_N:
         return(((long)(dayStartT / 86400) % z.everyN) == 0);
     }
   return(false);
  }

//+------------------------------------------------------------------+
//| Custom indicator initialization function                          |
//+------------------------------------------------------------------+
int OnInit()
  {
   ArrayResize(g_zones, 0);
   bool ok = true;
   ok = AddZone(InpUse1, InpName1, InpFrom1, InpTo1, InpRepeat1, InpDays1, InpDom1, InpEveryN1, InpColor1, InpTransp1) && ok;
   ok = AddZone(InpUse2, InpName2, InpFrom2, InpTo2, InpRepeat2, InpDays2, InpDom2, InpEveryN2, InpColor2, InpTransp2) && ok;
   ok = AddZone(InpUse3, InpName3, InpFrom3, InpTo3, InpRepeat3, InpDays3, InpDom3, InpEveryN3, InpColor3, InpTransp3) && ok;
   ok = AddZone(InpUse4, InpName4, InpFrom4, InpTo4, InpRepeat4, InpDays4, InpDom4, InpEveryN4, InpColor4, InpTransp4) && ok;
   ok = AddZone(InpUse5, InpName5, InpFrom5, InpTo5, InpRepeat5, InpDays5, InpDom5, InpEveryN5, InpColor5, InpTransp5) && ok;
   ok = AddZone(InpUse6, InpName6, InpFrom6, InpTo6, InpRepeat6, InpDays6, InpDom6, InpEveryN6, InpColor6, InpTransp6) && ok;
   ok = AddZone(InpUse7, InpName7, InpFrom7, InpTo7, InpRepeat7, InpDays7, InpDom7, InpEveryN7, InpColor7, InpTransp7) && ok;
   ok = AddZone(InpUse8, InpName8, InpFrom8, InpTo8, InpRepeat8, InpDays8, InpDom8, InpEveryN8, InpColor8, InpTransp8) && ok;
   if(!ok)
      return(INIT_PARAMETERS_INCORRECT);

   IndicatorSetString(INDICATOR_SHORTNAME, "TradingTimeZones");
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Deinitialization                                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   ObjectsDeleteAll(ChartID(), g_objPrefix, -1, -1);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Draw every zone occurrence inside the visible chart range        |
//+------------------------------------------------------------------+
void Redraw()
  {
   long   chartId   = ChartID();
   int    nZones    = ArraySize(g_zones);

   //--- visible bar window
   long firstBar = ChartGetInteger(chartId, CHART_FIRST_VISIBLE_BAR);
   long visible  = ChartGetInteger(chartId, CHART_VISIBLE_BARS);
   if(firstBar < 0 || visible <= 0)
      return;
   long lastBar = firstBar - visible + 1;
   if(lastBar < 0)
      lastBar = 0;
   lastBar -= InpExtraBars;
   if(lastBar < 0)
      lastBar = 0;
   long firstIdx = firstBar + InpExtraBars / 2;
   if(firstIdx > iBars(_Symbol, _Period) - 1)
      firstIdx = iBars(_Symbol, _Period) - 1;

   datetime tLeft  = (datetime)((long)iTime(_Symbol, _Period, (int)firstIdx) - 86400);
   datetime tRight = (datetime)((long)iTime(_Symbol, _Period, (int)lastBar)  + 86400);

   //--- visible price range
   double pMin =  DBL_MAX, pMax = -DBL_MAX;
   for(long b = lastBar; b <= firstIdx; b++)
     {
      double lo = iLow(_Symbol, _Period, (int)b);
      double hi = iHigh(_Symbol, _Period, (int)b);
      if(lo == EMPTY_VALUE || hi == EMPTY_VALUE)
         continue;
      if(lo < pMin) pMin = lo;
      if(hi > pMax) pMax = hi;
     }
   if(pMin == DBL_MAX || pMax == -DBL_MAX || pMax <= pMin)
      return;

   //--- clear old objects
   ObjectsDeleteAll(chartId, g_objPrefix, -1, -1);

   color  bg      = (color)ChartGetInteger(chartId, CHART_COLOR_BACKGROUND);
   long   shiftS  = GetShiftSeconds();
   int    objIdx  = 0;

   for(int z = 0; z < nZones; z++)
     {
      color  fillCol = BlendColor(g_zones[z].col, bg, (100.0 - g_zones[z].trans) / 100.0);

      for(datetime ds = DayStart(tLeft); ds <= tRight; ds = DayStart(ds + 86400))
        {
         if(!MatchesDay(g_zones[z], ds))
            continue;
         datetime s = (datetime)((long)ds + g_zones[z].fromMin * 60 + shiftS);
         datetime e = (datetime)((long)ds + g_zones[z].toMin   * 60 + shiftS);
         if(e <= s)
            e += 86400;                     // zone crosses midnight
         if(e < tLeft || s > tRight)
            continue;

         if(InpShowFill)
           {
            string rn = StringFormat("%sF%d", g_objPrefix, objIdx);
            if(ObjectCreate(chartId, rn, OBJ_RECTANGLE, 0, s, pMin, e, pMax))
              {
               ObjectSetInteger(chartId, rn, OBJPROP_COLOR, fillCol);
               ObjectSetInteger(chartId, rn, OBJPROP_STYLE, STYLE_SOLID);
               ObjectSetInteger(chartId, rn, OBJPROP_FILL, true);
               ObjectSetInteger(chartId, rn, OBJPROP_BACK, true);
               ObjectSetInteger(chartId, rn, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(chartId, rn, OBJPROP_SELECTED, false);
               ObjectSetInteger(chartId, rn, OBJPROP_HIDDEN, true);
              }
           }
         if(InpShowLines)
           {
            string ln1 = StringFormat("%sL1%d", g_objPrefix, objIdx);
            string ln2 = StringFormat("%sL2%d", g_objPrefix, objIdx);
            if(ObjectCreate(chartId, ln1, OBJ_VLINE, 0, s, 0))
              {
               ObjectSetInteger(chartId, ln1, OBJPROP_COLOR, g_zones[z].col);
               ObjectSetInteger(chartId, ln1, OBJPROP_STYLE, InpLineStyle);
               ObjectSetInteger(chartId, ln1, OBJPROP_WIDTH, InpLineWidth);
               ObjectSetInteger(chartId, ln1, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(chartId, ln1, OBJPROP_HIDDEN, true);
              }
            if(ObjectCreate(chartId, ln2, OBJ_VLINE, 0, e, 0))
              {
               ObjectSetInteger(chartId, ln2, OBJPROP_COLOR, g_zones[z].col);
               ObjectSetInteger(chartId, ln2, OBJPROP_STYLE, InpLineStyle);
               ObjectSetInteger(chartId, ln2, OBJPROP_WIDTH, InpLineWidth);
               ObjectSetInteger(chartId, ln2, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(chartId, ln2, OBJPROP_HIDDEN, true);
              }
           }
         if(InpShowLabels)
           {
            string tn = StringFormat("%sT%d", g_objPrefix, objIdx);
            if(ObjectCreate(chartId, tn, OBJ_TEXT, 0, s, pMax))
              {
               ObjectSetString(chartId, tn, OBJPROP_TEXT, g_zones[z].name);
               ObjectSetInteger(chartId, tn, OBJPROP_COLOR, g_zones[z].col);
               ObjectSetInteger(chartId, tn, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
               ObjectSetInteger(chartId, tn, OBJPROP_FONTSIZE, InpLabelFontSize);
               ObjectSetString(chartId, tn, OBJPROP_FONT, "Arial");
               ObjectSetInteger(chartId, tn, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(chartId, tn, OBJPROP_HIDDEN, true);
              }
           }
         objIdx++;
        }
     }
   ChartRedraw(chartId);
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
   if(rates_total < 2)
      return(0);
   //--- redraw on new bar
   if(time[rates_total - 1] != g_lastBarTime)
     {
      g_lastBarTime = time[rates_total - 1];
      Redraw();
     }
   return(rates_total);
  }

//+------------------------------------------------------------------+
//| Chart events: redraw on scroll / resize (throttled)               |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
  {
   if(id == CHARTEVENT_CHART_CHANGE)
     {
      uint now = GetTickCount();
      if(now - g_lastChartMove > 300)
        {
         g_lastChartMove = now;
         Redraw();
        }
     }
  }
//+------------------------------------------------------------------+
