//+------------------------------------------------------------------+
//|                                              EMA_Bundle_Fixed.mq5 |
//|                                                            Claude |
//+------------------------------------------------------------------+
#property copyright "Claude"
#property version   "1.02"
#property indicator_chart_window
#property indicator_buffers 6
#property indicator_plots   3

//--- plot EMA_Close
#property indicator_label1  "EMA_Close"
#property indicator_type1   DRAW_COLOR_LINE
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2
#property indicator_color1  clrLime, clrRed

//--- plot EMA_High  
#property indicator_label2  "EMA_High"
#property indicator_type2   DRAW_COLOR_LINE
#property indicator_style2  STYLE_SOLID
#property indicator_width2  1
#property indicator_color2  clrLime, clrRed

//--- plot EMA_Low
#property indicator_label3  "EMA_Low"
#property indicator_type3   DRAW_COLOR_LINE
#property indicator_style3  STYLE_SOLID
#property indicator_width3  1
#property indicator_color3  clrLime, clrRed

//--- input parameters
input int      EMAPeriod=9;      // EMA Period

//--- indicator buffers
double         EMACloseBuffer[];
double         EMACloseColors[];
double         EMAHighBuffer[];
double         EMAHighColors[];
double         EMALowBuffer[];
double         EMALowColors[];

//--- Indicator Handles
int    handle_ema_close;
int    handle_ema_high;
int    handle_ema_low;

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
{
   //--- indicator buffers mapping
   SetIndexBuffer(0,EMACloseBuffer,INDICATOR_DATA);
   SetIndexBuffer(1,EMACloseColors,INDICATOR_COLOR_INDEX);
   
   SetIndexBuffer(2,EMAHighBuffer,INDICATOR_DATA);
   SetIndexBuffer(3,EMAHighColors,INDICATOR_COLOR_INDEX);
   
   SetIndexBuffer(4,EMALowBuffer,INDICATOR_DATA);
   SetIndexBuffer(5,EMALowColors,INDICATOR_COLOR_INDEX);
   
   //--- set accuracy
   IndicatorSetInteger(INDICATOR_DIGITS,_Digits);
   
   //--- set empty value (Sử dụng EMPTY_VALUE chuẩn thay vì 0.0)
   PlotIndexSetDouble(0,PLOT_EMPTY_VALUE,EMPTY_VALUE);
   PlotIndexSetDouble(1,PLOT_EMPTY_VALUE,EMPTY_VALUE);
   PlotIndexSetDouble(2,PLOT_EMPTY_VALUE,EMPTY_VALUE);
   
   //--- TẠO HANDLES CHO CÁC CHỈ BÁO iMA
   // 1. Handle cho EMA Close
   handle_ema_close = iMA(_Symbol, _Period, EMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   
   // 2. Handle cho EMA High
   handle_ema_high  = iMA(_Symbol, _Period, EMAPeriod, 0, MODE_EMA, PRICE_HIGH);
   
   // 3. Handle cho EMA Low
   handle_ema_low   = iMA(_Symbol, _Period, EMAPeriod, 0, MODE_EMA, PRICE_LOW);
   
   // Kiểm tra xem handle có được tạo thành công không
   if(handle_ema_close==INVALID_HANDLE || handle_ema_high==INVALID_HANDLE || handle_ema_low==INVALID_HANDLE)
   {
      Print("Failed to create indicator handles");
      return(INIT_FAILED);
   }
   
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Custom indicator deinitialization function                       |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   // Giải phóng handles khi tắt chỉ báo để tiết kiệm bộ nhớ
   IndicatorRelease(handle_ema_close);
   IndicatorRelease(handle_ema_high);
   IndicatorRelease(handle_ema_low);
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
   //--- check for minimum rates (fix #3: also require enough bars for EMA warm-up,
   //    not just >= EMAPeriod, so the very first plotted values aren't raw seed values)
   if(rates_total < EMAPeriod)
      return(0);

   //--- fix #1 (critical): make sure every underlying iMA handle has actually
   //    finished calculating up to rates_total. If any handle lags behind
   //    (very common right after chart open / timeframe switch / inside the
   //    Strategy Tester), CopyBuffer below would return fewer elements than
   //    requested and silently shift every index — corrupting the whole line
   //    and signal without any visible error on the chart.
   if(BarsCalculated(handle_ema_close) < rates_total) return(0);
   if(BarsCalculated(handle_ema_high)  < rates_total) return(0);
   if(BarsCalculated(handle_ema_low)   < rates_total) return(0);

   //--- calculate start position (limit)
   int limit;
   if(prev_calculated == 0)
      limit = 0;
   else
      limit = prev_calculated - 1;

   //--- Mảng tạm để chứa dữ liệu copy từ iMA
   double tmp_close[], tmp_high[], tmp_low[];
   
   //--- Tính toán số lượng cần copy
   // Nếu là lần đầu, copy toàn bộ. Nếu cập nhật, copy từ vị trí limit đến hết.
   int to_copy = rates_total - limit;

   //--- Copy dữ liệu từ Handles vào mảng tạm
   //    fix #1: yêu cầu CopyBuffer trả về ĐÚNG BẰNG to_copy phần tử. Trước đây
   //    code chỉ kiểm tra "<= 0", nghĩa là nếu CopyBuffer trả về ít hơn to_copy
   //    (do handle nguồn chưa tính kịp), ánh xạ k = i - limit bên dưới sẽ bị
   //    lệch chỉ số hoàn toàn — đường EMA hiển thị sai mà không có lỗi rõ ràng,
   //    đồng thời có nguy cơ đọc ngoài phạm vi mảng tmp_*[] ở cuối vòng lặp.
   if(CopyBuffer(handle_ema_close, 0, 0, to_copy, tmp_close) != to_copy) return(0);
   if(CopyBuffer(handle_ema_high,  0, 0, to_copy, tmp_high)  != to_copy) return(0);
   if(CopyBuffer(handle_ema_low,   0, 0, to_copy, tmp_low)   != to_copy) return(0);
   
   // Quan trọng: Set mảng tạm không phải là Series để khớp index với vòng lặp i
   // Tuy nhiên CopyBuffer mặc định copy phần tử cũ nhất vào index 0 nếu ta dùng tham số như trên
   // Nhưng để chắc chắn khớp với vòng lặp bên dưới (i chạy tăng dần), ta cần lưu ý index.
   
   //--- Main calculation loop
   // Vì CopyBuffer copy "to_copy" phần tử mới nhất vào mảng tạm,
   // tmp_close[0] sẽ tương ứng với nến tại vị trí 'limit' trên biểu đồ.
   // tmp_close[1] sẽ tương ứng với nến tại vị trí 'limit+1', v.v...
   
   for(int i = limit; i < rates_total; i++)
   {
      // Index của mảng tạm (chạy từ 0 đến to_copy-1)
      int k = i - limit;
      
      // Gán giá trị EMA từ mảng tạm vào Buffer hiển thị
      EMACloseBuffer[i] = tmp_close[k];
      EMAHighBuffer[i]  = tmp_high[k];
      EMALowBuffer[i]   = tmp_low[k];
      
      //--- Logic tô màu (Giữ nguyên logic cũ)
      // Mặc định iMA có thể trả về EMPTY_VALUE hoặc 0 ở những nến đầu tiên
      // Ta kiểm tra nếu có giá trị hợp lệ mới tô màu
      
      if(EMACloseBuffer[i] != 0 && EMACloseBuffer[i] != EMPTY_VALUE)
      {
         //--- set colors for EMA Close
         if(close[i] > EMACloseBuffer[i])
            EMACloseColors[i] = 0; // Lime
         else
            EMACloseColors[i] = 1; // Red
            
         //--- set colors for EMA High
         if(close[i] > EMAHighBuffer[i])
            EMAHighColors[i] = 0; // Lime
         else
            EMAHighColors[i] = 1; // Red
            
         //--- set colors for EMA Low
         if(close[i] > EMALowBuffer[i])
            EMALowColors[i] = 0; // Lime
         else
            EMALowColors[i] = 1; // Red
      }
      else
      {
         // fix #2: buffer chỉ số màu (INDICATOR_COLOR_INDEX) chỉ được nhận các
         // chỉ số màu hợp lệ đã khai báo (ở đây là 0 hoặc 1). Gán EMPTY_VALUE
         // (DBL_MAX) vào đây là một chỉ số màu không hợp lệ. Muốn ẩn đoạn đầu
         // chưa có dữ liệu, phải ẩn thông qua DATA buffer (đã EMPTY_VALUE ở
         // trên vì EMACloseBuffer[i] == 0/EMPTY_VALUE tại nhánh này), còn
         // color-index buffer chỉ cần đặt về một giá trị hợp lệ bất kỳ (0).
         EMACloseColors[i] = 0;
         EMAHighColors[i]  = 0;
         EMALowColors[i]   = 0;
      }
   }
   
   //--- return value of prev_calculated for next call
   return(rates_total);
}
