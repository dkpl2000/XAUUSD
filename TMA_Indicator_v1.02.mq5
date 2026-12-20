//+------------------------------------------------------------------+
//|                                            TMA_Indicator.mq5     |
//|              Triangular Moving Average - LWMA + Lambda Weights   |
//|                                                                  |
//|  v1.02: the calculation now lives in TMA_Core.mqh, shared with   |
//|  SMC_Signal_Suite, so both indicators use the same formula.      |
//|  Keep TMA_Core.mqh in the same folder (or MQL5\Include).         |
//|                                                                  |
//|  How it works:                                                   |
//|    0. Pre-smooth the applied price with a Lambda-LWMA            |
//|       (SmoothPeriod = 1 disables this step)                      |
//|    1. First  Lambda-LWMA pass over the smoothed price (Period)   |
//|    2. Second Lambda-LWMA pass over the first result (Period)     |
//|       -> the Triangular MA (double-smoothed)                     |
//|    3. Line color: Blue = rising, Magenta = falling               |
//|                                                                  |
//|  Weight of the bar at offset j (0 = newest): (Period - j)^Lambda |
//|  First valid bar = (SmoothPeriod-1) + 2*(Period-1)               |
//+------------------------------------------------------------------+
#property copyright   "Custom Indicator"
#property link        ""
#property version     "1.02"
#property description "Triangular Moving Average (TMA), Lambda-weighted, shared core"

#property indicator_chart_window
#property indicator_buffers 5
#property indicator_plots   1

//--- Plot 0: TMA line with two colours
#property indicator_label1  "TMA"
#property indicator_type1   DRAW_COLOR_LINE
#property indicator_color1  clrDodgerBlue, clrMagenta   // 0=Rising  1=Falling
#property indicator_style1  STYLE_SOLID
#property indicator_width1  3

#include "TMA_Core.mqh"

//+------------------------------------------------------------------+
//|  Input Parameters                                                |
//+------------------------------------------------------------------+
input group            "=== MA Settings ==="
input int              InpPeriod       = 14;   // Period
input double           InpMALambda     = 1.0;  // MA Lambda (weight exponent)

input group            "=== Price Pre-Smoothing ==="
input int              InpSmoothPeriod = 1;    // Price Smoothing Period (1 = off)
input double           InpSmoothLambda = 5.0;  // Price Smoothing Lambda

input group            "=== Price Source ==="
input ENUM_APPLIED_PRICE InpPrice      = PRICE_CLOSE; // Applied Price

//--- buffers (all chronological: 0 = oldest bar)
double ExtTMA[];          // [0] final TMA        -> plotted
double ExtColor[];        // [1] color index      -> 0 = blue, 1 = magenta
double ExtFirstPass[];    // [2] first LWMA pass  (hidden)
double ExtSmoothed[];     // [3] smoothed price   (hidden)
double ExtPrice[];        // [4] applied price    (hidden)

CTmaCalc g_tma;

//+------------------------------------------------------------------+
int OnInit()
  {
   if(!g_tma.Init(InpPeriod, InpMALambda, InpSmoothPeriod, InpSmoothLambda))
     {
      Alert("TMA: need Period >= 2, Smoothing Period >= 1 and Lambda values > 0");
      return INIT_PARAMETERS_INCORRECT;
     }

   SetIndexBuffer(0, ExtTMA,       INDICATOR_DATA);
   SetIndexBuffer(1, ExtColor,     INDICATOR_COLOR_INDEX);
   SetIndexBuffer(2, ExtFirstPass, INDICATOR_CALCULATIONS);
   SetIndexBuffer(3, ExtSmoothed,  INDICATOR_CALCULATIONS);
   SetIndexBuffer(4, ExtPrice,     INDICATOR_CALCULATIONS);

   ArraySetAsSeries(ExtTMA,       false);
   ArraySetAsSeries(ExtColor,     false);
   ArraySetAsSeries(ExtFirstPass, false);
   ArraySetAsSeries(ExtSmoothed,  false);
   ArraySetAsSeries(ExtPrice,     false);

   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, g_tma.FirstValid());

   IndicatorSetString(INDICATOR_SHORTNAME,
                      StringFormat("TMA(%d | L=%.2f | sp=%d | sL=%.2f)",
                                   InpPeriod, InpMALambda,
                                   InpSmoothPeriod, InpSmoothLambda));
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
double GetPrice(const ENUM_APPLIED_PRICE mode,
                const double &open[], const double &high[],
                const double &low[],  const double &close[], const int idx)
  {
   switch(mode)
     {
      case PRICE_OPEN:     return open[idx];
      case PRICE_HIGH:     return high[idx];
      case PRICE_LOW:      return low[idx];
      case PRICE_CLOSE:    return close[idx];
      case PRICE_MEDIAN:   return (high[idx] + low[idx]) / 2.0;
      case PRICE_TYPICAL:  return (high[idx] + low[idx] + close[idx]) / 3.0;
      case PRICE_WEIGHTED: return (high[idx] + low[idx] + close[idx] * 2.0) / 4.0;
      default:             return close[idx];
     }
  }

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long   &tick_volume[],
                const long   &volume[],
                const int    &spread[])
  {
   if(rates_total <= g_tma.FirstValid())
      return 0;

   ArraySetAsSeries(open,  false);
   ArraySetAsSeries(high,  false);
   ArraySetAsSeries(low,   false);
   ArraySetAsSeries(close, false);

   int start = (prev_calculated > 0) ? prev_calculated - 1 : 0;
   if(start < 0)
      start = 0;

   for(int i = start; i < rates_total; i++)
     {
      ExtPrice[i] = GetPrice(InpPrice, open, high, low, close, i);
      g_tma.Update(i, ExtPrice, ExtSmoothed, ExtFirstPass, ExtTMA);

      if(ExtTMA[i] == EMPTY_VALUE)
        {
         ExtColor[i] = 0;
         continue;
        }

      if(i > 0 && ExtTMA[i - 1] != EMPTY_VALUE)
        {
         if(ExtTMA[i] > ExtTMA[i - 1])
            ExtColor[i] = 0;                 // rising  -> blue
         else
            if(ExtTMA[i] < ExtTMA[i - 1])
               ExtColor[i] = 1;              // falling -> magenta
            else
               ExtColor[i] = ExtColor[i - 1];// flat    -> keep colour
        }
      else
         ExtColor[i] = 0;                    // first valid bar
     }

   return rates_total;
  }
//+------------------------------------------------------------------+
