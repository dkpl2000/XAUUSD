//+------------------------------------------------------------------+
//| SMC_Structure_BOS_CHoCH.mq5                                      |
//| MQL5 port of the BOS / CHoCH structure logic of                  |
//| "Smart Money Concepts [LuxAlgo]" (CC BY-NC-SA 4.0)               |
//|                                                                  |
//| Ported: swing structure (default 50) + internal structure (5),   |
//|         confluence filter, Historical/Present mode, swing points |
//| Not ported: order blocks, EQH/EQL, FVG, MTF levels, premium/     |
//|             discount zones, strong/weak high/low, candle colors  |
//+------------------------------------------------------------------+
#property copyright "Logic from LuxAlgo Smart Money Concepts - CC BY-NC-SA 4.0"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

enum ENUM_SMC_MODE   { SMC_HISTORICAL = 0, SMC_PRESENT = 1 };
enum ENUM_SMC_FILTER { SMC_ALL = 0, SMC_BOS = 1, SMC_CHOCH = 2 };
enum ENUM_SMC_SIZE   { SMC_TINY = 7, SMC_SMALL = 8, SMC_NORMAL = 10 };

//--- Inputs --------------------------------------------------------
input group "Smart Money Concepts"
input ENUM_SMC_MODE   InpMode           = SMC_HISTORICAL;     // Mode

input group "Real Time Internal Structure"
input bool            InpShowInternal   = true;               // Show Internal Structure
input ENUM_SMC_FILTER InpIntBull        = SMC_ALL;            // Bullish Structure
input color           InpIntBullColor   = C'8,153,129';       // Bullish color
input ENUM_SMC_FILTER InpIntBear        = SMC_ALL;            // Bearish Structure
input color           InpIntBearColor   = C'242,54,69';       // Bearish color
input bool            InpIntConfluence  = false;              // Confluence Filter
input ENUM_SMC_SIZE   InpIntSize        = SMC_TINY;           // Internal Label Size
input int             InpIntLen         = 5;                  // Internal pivot length (Pine: 5)

input group "Real Time Swing Structure"
input bool            InpShowSwing      = true;               // Show Swing Structure
input ENUM_SMC_FILTER InpSwingBull      = SMC_ALL;            // Bullish Structure
input color           InpSwingBullColor = C'8,153,129';       // Bullish color
input ENUM_SMC_FILTER InpSwingBear      = SMC_ALL;            // Bearish Structure
input color           InpSwingBearColor = C'242,54,69';       // Bearish color
input ENUM_SMC_SIZE   InpSwingSize      = SMC_SMALL;          // Swing Label Size
input int             InpSwingLen       = 50;                 // Swing pivot length (Pine: 50)
input bool            InpShowSwingPts   = true;              // Show Swing Points (HH/HL/LH/LL)

input group "Performance / Alerts"
input int             InpDrawBars       = 1000;               // Only draw structures in last N bars
input int             InpMaxStructures  = 50;                // Max structures kept on chart
input bool            InpAlert          = false;              // Popup alert on new BOS/CHoCH

//--- Data ----------------------------------------------------------
#define PFX  "SMCS_"
#define P_SH 0   // swing high pivot
#define P_SL 1   // swing low pivot
#define P_IH 2   // internal high pivot
#define P_IL 3   // internal low pivot

struct SmcPivot
  {
   double cur;      // currentLevel
   double last;     // lastLevel
   bool   crossed;
   int    idx;      // bar index of the pivot
   bool   has;      // false = na
  };

struct SmcState
  {
   int      legSwing;   // 0 = bearish leg, 1 = bullish leg (Pine: var leg = 0)
   int      legInt;
   int      biasSwing;  // 0 = neutral, +1 bullish, -1 bearish
   int      biasInt;
   bool     bullBar;
   bool     bearBar;
   SmcPivot p[4];
  };

SmcState g_s;
int      g_last     = -1;      // last processed (closed) bar index
int      g_alertBar = -1;      // bar for which alerts are allowed

string   g_names[];            // objects in creation order
int      g_head = 0;
string   g_lastLine[4];        // for Present mode
string   g_lastText[4];

//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpSwingLen < 2 || InpIntLen < 2)
      return(INIT_PARAMETERS_INCORRECT);
   IndicatorSetString(INDICATOR_SHORTNAME, "SMC Structure (BOS/CHoCH)");
   ResetState();
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   ObjectsDeleteAll(0, PFX);
  }

//+------------------------------------------------------------------+
void ResetState()
  {
   g_s.legSwing  = 0;
   g_s.legInt    = 0;
   g_s.biasSwing = 0;
   g_s.biasInt   = 0;
   g_s.bullBar   = true;
   g_s.bearBar   = true;
   for(int k = 0; k < 4; k++)
     {
      g_s.p[k].cur     = 0;
      g_s.p[k].last    = 0;
      g_s.p[k].crossed = false;
      g_s.p[k].idx     = -1;
      g_s.p[k].has     = false;
      g_lastLine[k]    = "";
      g_lastText[k]    = "";
     }
   ArrayResize(g_names, 0);
   g_head = 0;
  }

//+------------------------------------------------------------------+
//| Object bookkeeping (Pine: max_lines_count / max_labels_count)    |
//+------------------------------------------------------------------+
void TrackName(const string n)
  {
   int sz = ArraySize(g_names);
   ArrayResize(g_names, sz + 1, 1024);
   g_names[sz] = n;

   int limit = 2 * MathMax(1, InpMaxStructures);
   while(ArraySize(g_names) - g_head > limit)
     {
      ObjectDelete(0, g_names[g_head]);
      g_head++;
     }
   if(g_head > 2000)
     {
      ArrayRemove(g_names, 0, g_head);
      g_head = 0;
     }
  }

bool FilterAllows(const ENUM_SMC_FILTER f, const bool choch)
  {
   return(f == SMC_ALL || (f == SMC_BOS && !choch) || (f == SMC_CHOCH && choch));
  }

//+------------------------------------------------------------------+
//| drawStructure(): line from pivot to break bar + label in middle  |
//+------------------------------------------------------------------+
void DrawStructure(const bool internal, const bool bullish, const int pivIdx,
                   const int i, const double level, const string tag,
                   const datetime &time[])
  {
   color col = bullish ? (internal ? InpIntBullColor : InpSwingBullColor)
                       : (internal ? InpIntBearColor : InpSwingBearColor);
   int   kind = (internal ? 0 : 2) + (bullish ? 0 : 1);
   string id  = IntegerToString((long)time[i]) + "_" + (internal ? "I" : "S") + (bullish ? "U" : "D");
   string nl  = PFX + "L_" + id;
   string nt  = PFX + "T_" + id;

   if(InpMode == SMC_PRESENT)
     {
      if(g_lastLine[kind] != "") ObjectDelete(0, g_lastLine[kind]);
      if(g_lastText[kind] != "") ObjectDelete(0, g_lastText[kind]);
     }

   ObjectDelete(0, nl);
   ObjectDelete(0, nt);

   ObjectCreate(0, nl, OBJ_TREND, 0, time[pivIdx], level, time[i], level);
   ObjectSetInteger(0, nl, OBJPROP_COLOR, col);
   ObjectSetInteger(0, nl, OBJPROP_STYLE, internal ? STYLE_DOT : STYLE_SOLID);
   ObjectSetInteger(0, nl, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, nl, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, nl, OBJPROP_RAY_LEFT, false);
   ObjectSetInteger(0, nl, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nl, OBJPROP_HIDDEN, true);
   TrackName(nl);

   int mid = (pivIdx + i + 1) / 2;       // math.round(0.5*(a+b))
   ObjectCreate(0, nt, OBJ_TEXT, 0, time[mid], level);
   ObjectSetString(0, nt, OBJPROP_TEXT, tag);
   ObjectSetString(0, nt, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, nt, OBJPROP_FONTSIZE, internal ? (int)InpIntSize : (int)InpSwingSize);
   ObjectSetInteger(0, nt, OBJPROP_COLOR, col);
   // bullish: label sits above the line, bearish: below the line
   ObjectSetInteger(0, nt, OBJPROP_ANCHOR, bullish ? ANCHOR_LOWER : ANCHOR_UPPER);
   ObjectSetInteger(0, nt, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nt, OBJPROP_HIDDEN, true);
   TrackName(nt);

   g_lastLine[kind] = nl;
   g_lastText[kind] = nt;
  }

//+------------------------------------------------------------------+
//| getCurrentStructure(): leg detection + pivot update              |
//+------------------------------------------------------------------+
void UpdatePivots(const int size, const bool internal, const int i, const bool draw,
                  const datetime &time[], const double &high[], const double &low[])
  {
   if(i < size) return;     // high[size] is na in Pine before this

   int leg  = internal ? g_s.legInt : g_s.legSwing;
   int prev = leg;

   // ta.highest(size) / ta.lowest(size): bars i-size+1 .. i
   double hh = high[i], ll = low[i];
   for(int k = 1; k < size; k++)
     {
      if(high[i - k] > hh) hh = high[i - k];
      if(low[i - k]  < ll) ll = low[i - k];
     }

   if(high[i - size] > hh)       leg = 0;   // newLegHigh -> BEARISH_LEG
   else if(low[i - size] < ll)   leg = 1;   // newLegLow  -> BULLISH_LEG

   if(internal) g_s.legInt = leg; else g_s.legSwing = leg;

   int ch = leg - prev;
   if(ch == 0) return;

   int s = i - size;                        // pivot bar

   if(ch == 1)   // start of bullish leg -> pivot LOW at low[size]
     {
      int k = internal ? P_IL : P_SL;
      bool had = g_s.p[k].has;
      g_s.p[k].last    = g_s.p[k].cur;
      g_s.p[k].cur     = low[s];
      g_s.p[k].crossed = false;
      g_s.p[k].idx     = s;
      g_s.p[k].has     = true;

      if(draw && InpShowSwingPts && !internal)
        {
         string txt = (had && g_s.p[k].cur < g_s.p[k].last) ? "LL" : "HL";
         string nm  = PFX + "P_" + IntegerToString((long)time[s]) + "_L";
         ObjectDelete(0, nm);
         ObjectCreate(0, nm, OBJ_TEXT, 0, time[s], low[s]);
         ObjectSetString(0, nm, OBJPROP_TEXT, txt);
         ObjectSetString(0, nm, OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 8);
         ObjectSetInteger(0, nm, OBJPROP_COLOR, InpSwingBullColor);
         ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_UPPER);
         ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
         TrackName(nm);
        }
     }
   else          // ch == -1: start of bearish leg -> pivot HIGH at high[size]
     {
      int k = internal ? P_IH : P_SH;
      bool had = g_s.p[k].has;
      g_s.p[k].last    = g_s.p[k].cur;
      g_s.p[k].cur     = high[s];
      g_s.p[k].crossed = false;
      g_s.p[k].idx     = s;
      g_s.p[k].has     = true;

      if(draw && InpShowSwingPts && !internal)
        {
         string txt = (had && g_s.p[k].cur > g_s.p[k].last) ? "HH" : "LH";
         string nm  = PFX + "P_" + IntegerToString((long)time[s]) + "_H";
         ObjectDelete(0, nm);
         ObjectCreate(0, nm, OBJ_TEXT, 0, time[s], high[s]);
         ObjectSetString(0, nm, OBJPROP_TEXT, txt);
         ObjectSetString(0, nm, OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 8);
         ObjectSetInteger(0, nm, OBJPROP_COLOR, InpSwingBearColor);
         ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LOWER);
         ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
         TrackName(nm);
        }
     }
  }

//+------------------------------------------------------------------+
//| displayStructure(): break detection, BOS vs CHoCH tag            |
//+------------------------------------------------------------------+
void CheckBreak(const bool internal, const int i, const bool draw,
                const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[])
  {
   int hk = internal ? P_IH : P_SH;
   int lk = internal ? P_IL : P_SL;
   int bias = internal ? g_s.biasInt : g_s.biasSwing;

   //--- confluence filter (copied literally from the Pine source) ---
   if(internal && InpIntConfluence)
     {
      double up   = high[i] - MathMax(close[i], open[i]);
      double down = MathMin(close[i], open[i] - low[i]);
      g_s.bullBar = up > down;
      g_s.bearBar = up < down;
     }

   //--- Bullish break: ta.crossover(close, high pivot) -------------
   if(g_s.p[hk].has && !g_s.p[hk].crossed && i > 0)
     {
      double lvl = g_s.p[hk].cur;
      bool extra = internal ? (g_s.p[P_IH].cur != g_s.p[P_SH].cur && g_s.bullBar) : true;

      if(close[i] > lvl && close[i - 1] <= lvl && extra)
        {
         bool choch = (bias == -1);
         string tag = choch ? "CHoCH" : "BOS";
         g_s.p[hk].crossed = true;
         bias = 1;

         bool show = internal ? (InpShowInternal && FilterAllows(InpIntBull, choch))
                              : (InpShowSwing    && FilterAllows(InpSwingBull, choch));
         if(draw && show)
            DrawStructure(internal, true, g_s.p[hk].idx, i, lvl, tag, time);

         if(InpAlert && i == g_alertBar)
            Alert(_Symbol, " ", EnumToString(_Period), (internal ? " Internal" : " Swing"), " Bullish ", tag);
        }
     }

   //--- Bearish break: ta.crossunder(close, low pivot) -------------
   if(g_s.p[lk].has && !g_s.p[lk].crossed && i > 0)
     {
      double lvl = g_s.p[lk].cur;
      bool extra = internal ? (g_s.p[P_IL].cur != g_s.p[P_SL].cur && g_s.bearBar) : true;

      if(close[i] < lvl && close[i - 1] >= lvl && extra)
        {
         bool choch = (bias == 1);
         string tag = choch ? "CHoCH" : "BOS";
         g_s.p[lk].crossed = true;
         bias = -1;

         bool show = internal ? (InpShowInternal && FilterAllows(InpIntBear, choch))
                              : (InpShowSwing    && FilterAllows(InpSwingBear, choch));
         if(draw && show)
            DrawStructure(internal, false, g_s.p[lk].idx, i, lvl, tag, time);

         if(InpAlert && i == g_alertBar)
            Alert(_Symbol, " ", EnumToString(_Period), (internal ? " Internal" : " Swing"), " Bearish ", tag);
        }
     }

   if(internal) g_s.biasInt = bias; else g_s.biasSwing = bias;
  }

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
   int need = MathMax(InpSwingLen, InpIntLen) + 3;
   if(rates_total < need)
      return(0);

   // Only CLOSED bars are processed (same result as Pine on historical bars,
   // and it never repaints). The forming bar is ignored.
   int lastClosed = rates_total - 2;

   int start;
   if(prev_calculated == 0 || g_last < 0 || g_last > lastClosed)
     {
      ObjectsDeleteAll(0, PFX);
      ResetState();
      start = 0;
      g_alertBar = -1;                 // no alerts while loading history
     }
   else
     {
      start = g_last + 1;
      g_alertBar = lastClosed;         // alert only for the newest closed bar
     }

   if(start > lastClosed)
      return(rates_total);

   int drawFrom = MathMax(0, lastClosed - MathMax(10, InpDrawBars));

   for(int i = start; i <= lastClosed; i++)
     {
      bool draw = (i >= drawFrom);

      // same call order as the Pine script
      UpdatePivots(InpSwingLen, false, i, draw, time, high, low);
      UpdatePivots(InpIntLen,   true,  i, draw, time, high, low);

      CheckBreak(true,  i, draw, time, open, high, low, close);   // internal first
      CheckBreak(false, i, draw, time, open, high, low, close);   // then swing
     }

   g_last = lastClosed;
   ChartRedraw();
   return(rates_total);
  }
//+------------------------------------------------------------------+
