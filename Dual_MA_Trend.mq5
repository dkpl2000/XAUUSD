//+------------------------------------------------------------------+
//|                                                Dual_MA_Trend.mq5 |
//|                                                           Claude |
//|  Two moving averages (Fast / Slow). Both lines change colour     |
//|  only when they cross each other:                                |
//|    Fast > Slow → Lime (Uptrend)                                  |
//|    Fast < Slow → Red  (Downtrend)                                |
//|    Fast = Slow → keeps the previous colour                       |
//+------------------------------------------------------------------+
#property copyright "Claude"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 7
#property indicator_plots   4

//--- plot 1: MA1 Uptrend
#property indicator_label1  "MA1 Uptrend"
#property indicator_type1   DRAW_LINE
#property indicator_style1  STYLE_SOLID
#property indicator_width1  4
#property indicator_color1  clrLime

//--- plot 2: MA1 Downtrend
#property indicator_label2  "MA1 Downtrend"
#property indicator_type2   DRAW_LINE
#property indicator_style2  STYLE_SOLID
#property indicator_width2  4
#property indicator_color2  clrRed

//--- plot 3: MA2 Uptrend
#property indicator_label3  "MA2 Uptrend"
#property indicator_type3   DRAW_LINE
#property indicator_style3  STYLE_SOLID
#property indicator_width3  4
#property indicator_color3  clrLime

//--- plot 4: MA2 Downtrend
#property indicator_label4  "MA2 Downtrend"
#property indicator_type4   DRAW_LINE
#property indicator_style4  STYLE_SOLID
#property indicator_width4  4
#property indicator_color4  clrRed

//--- input parameters
input int                FastMAPeriod = 50;           // Fast MA Period
input int                SlowMAPeriod = 58;           // Slow MA Period
input ENUM_MA_METHOD     MAMethod     = MODE_EMA;     // MA Method
input ENUM_APPLIED_PRICE AppliedPrice = PRICE_CLOSE;  // Applied Price
input bool               ShowFastMA   = true;         // Show Fast MA line
input bool               ShowSlowMA   = true;         // Show Slow MA line

//--- plot buffers
double MA1UpBuffer[];
double MA1DownBuffer[];
double MA2UpBuffer[];
double MA2DownBuffer[];

//--- calculation buffers
double MA1Raw[];
double MA2Raw[];
double CrossTrend[]; // +1 Fast above Slow, -1 Fast below Slow

//--- indicator handles
int handle_ma1 = INVALID_HANDLE;
int handle_ma2 = INVALID_HANDLE;

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
{
   if(FastMAPeriod < 1 || SlowMAPeriod < 1)
   {
      Print("Invalid input: MA periods must be >= 1");
      return(INIT_PARAMETERS_INCORRECT);
   }

   //--- buffers mapping
   SetIndexBuffer(0, MA1UpBuffer,   INDICATOR_DATA);
   SetIndexBuffer(1, MA1DownBuffer, INDICATOR_DATA);
   SetIndexBuffer(2, MA2UpBuffer,   INDICATOR_DATA);
   SetIndexBuffer(3, MA2DownBuffer, INDICATOR_DATA);
   SetIndexBuffer(4, MA1Raw,        INDICATOR_CALCULATIONS);
   SetIndexBuffer(5, MA2Raw,        INDICATOR_CALCULATIONS);
   SetIndexBuffer(6, CrossTrend,    INDICATOR_CALCULATIONS);

   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);

   //--- empty values and draw begin
   for(int p = 0; p < 4; p++)
      PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, FastMAPeriod);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, FastMAPeriod);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, SlowMAPeriod);
   PlotIndexSetInteger(3, PLOT_DRAW_BEGIN, SlowMAPeriod);

   //--- show / hide each line
   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, ShowFastMA ? DRAW_LINE : DRAW_NONE);
   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, ShowFastMA ? DRAW_LINE : DRAW_NONE);
   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, ShowSlowMA ? DRAW_LINE : DRAW_NONE);
   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, ShowSlowMA ? DRAW_LINE : DRAW_NONE);

   //--- MA handles
   handle_ma1 = iMA(_Symbol, _Period, FastMAPeriod, 0, MAMethod, AppliedPrice);
   handle_ma2 = iMA(_Symbol, _Period, SlowMAPeriod, 0, MAMethod, AppliedPrice);

   if(handle_ma1 == INVALID_HANDLE || handle_ma2 == INVALID_HANDLE)
   {
      Print("Failed to create iMA handles, error ", GetLastError());
      return(INIT_FAILED);
   }

   IndicatorSetString(INDICATOR_SHORTNAME,
                      StringFormat("Dual MA Trend (%d, %d)", FastMAPeriod, SlowMAPeriod));

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Custom indicator deinitialization function                       |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(handle_ma1 != INVALID_HANDLE) IndicatorRelease(handle_ma1);
   if(handle_ma2 != INVALID_HANDLE) IndicatorRelease(handle_ma2);
}

//+------------------------------------------------------------------+
//| Custom indicator iteration function                              |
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

   //--- wait until both MA handles are fully calculated
   if(BarsCalculated(handle_ma1) < rates_total) return(0);
   if(BarsCalculated(handle_ma2) < rates_total) return(0);

   //--- start position
   int limit = (prev_calculated == 0) ? 0 : prev_calculated - 1;
   int to_copy = rates_total - limit;

   //--- copy MA values (non-series arrays: tmp[0] ↔ bar 'limit')
   double tmp1[], tmp2[];
   if(CopyBuffer(handle_ma1, 0, 0, to_copy, tmp1) != to_copy) return(0);
   if(CopyBuffer(handle_ma2, 0, 0, to_copy, tmp2) != to_copy) return(0);

   for(int i = limit; i < rates_total; i++)
   {
      int k = i - limit;

      MA1Raw[i] = tmp1[k];
      MA2Raw[i] = tmp2[k];

      //--- trend changes only on a crossover of the two MAs
      if(MA1Raw[i] > MA2Raw[i])
         CrossTrend[i] = 1;
      else if(MA1Raw[i] < MA2Raw[i])
         CrossTrend[i] = -1;
      else
         CrossTrend[i] = (i > 0) ? CrossTrend[i - 1] : 1;

      //--- plot buffers
      MA1UpBuffer[i]   = (ShowFastMA && CrossTrend[i] > 0) ? MA1Raw[i] : EMPTY_VALUE;
      MA1DownBuffer[i] = (ShowFastMA && CrossTrend[i] < 0) ? MA1Raw[i] : EMPTY_VALUE;
      MA2UpBuffer[i]   = (ShowSlowMA && CrossTrend[i] > 0) ? MA2Raw[i] : EMPTY_VALUE;
      MA2DownBuffer[i] = (ShowSlowMA && CrossTrend[i] < 0) ? MA2Raw[i] : EMPTY_VALUE;
   }

   return(rates_total);
}
//+------------------------------------------------------------------+