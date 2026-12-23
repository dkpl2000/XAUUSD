#property copyright   "Copyright 2027, Simple Forex Tools"
#property link        "https://t.me/simpleforextools"
#property version "1.20"
#property strict
#include <Trade\Trade.mqh>
#include <Canvas\Canvas.mqh>

enum LotPolicy
{
   FixedLots, BalanceLots, RiskOneHalf, RiskTwoHalf, RiskFive,
   RiskTen, RiskFifteen, CustomRisk, DailyLossRisk
};
enum Direction { BothDirections, LongOnly, ShortOnly, EntriesOff };
enum CalendarFilter { NewsOff, HighImpact, MediumAndHigh, AllImpacts };
enum DashboardTheme { ThemeGold, ThemeSilver, ThemeLime, ThemeBlue };
enum PanelScale { AutoScale, Scale90, Scale100, Scale115, Scale130, Scale150, Scale175, Scale200 };

input string Notice = "Trading are risky! Trade only if you can loss your money";
input string SimpleForexTeam__ = "free tools for forex! Join our channel for more free eas";
input string The_our_telegram = "https://t.me/simpleforextools";
input string VIP_group = "https://t.me/simpleforextools/15332";
input group "MONEY MANAGEMENT"
input LotPolicy InpLotMode = RiskFive;
input double InpFixedLot = 0.01;
input double InpBalancePerLot = 1000.0;
input double InpCustomRisk = 1.0;
input double InpPropDailyLoss = 5.0;
input group "TRADING"
input Direction InpTradeSide = BothDirections;
input double InpMaxSpread = 0.6;
input int InpMagic = 53450;
input string InpComment = "Imperion Gold";
input group "NEWS FILTER"
input CalendarFilter InpNewsFilter = HighImpact;
input double InpHoursBefore = 2.0;
input double InpHoursAfter = 1.0;
input group "DISPLAY"
sinput bool InpShowDashboard = true;
sinput DashboardTheme InpTheme = ThemeGold;
sinput ENUM_BASE_CORNER InpDashCorner = CORNER_LEFT_UPPER;
sinput PanelScale InpDashScale = AutoScale;
sinput bool InpVisTrades = true;
sinput bool InpVisPosition = true;
sinput bool InpVisSignals = true;
sinput bool InpShowZones = true;
sinput bool InpChartTheme = true;

// OnTick 0x4be1..0x14bd2. The compiler unrolled 12 groups of calls to fu5745.
// Hours count actual H1 bars starting with the first bar of the current W1.
// Duplicate hours have distinct setups and must retain their original order.
struct Setup
{
   int hour;
   int endSecond;
   int startSecond;
   int shift;
   int bars;
   int reverse;
   int momentum;
   int rsiPeriod;
   int threshold;
   int offset;
   int atrBand;
};

const Setup setups[] =
{
   // gv122
   {  1,2880,   0,70,15,0,0, 2,35,   0,2},
   {  2,3240,1800,60,15,1,0, 2,30, 200,2},
   {  3,2880,   0,60,65,0,0, 2,30, 400,1},
   {  4,3240,1080,30,45,0,1,11,40,-500,3},
   {  5,2520,   0,40,65,0,1, 5,45, 500,3},
   {  5,3240,1440,40,25,1,1, 2,40, 600,2},
   {  6,3240, 360,60, 5,0,0, 2,45, 100,3},
   {  8,3240,   0,50,75,0,0, 2,45,   0,1},
   {  9,3600, 720,50,15,0,0, 8,45,   0,2},
   {  9,1440, 360,30, 5,0,1, 5,30, 300,2},
   // gv123
   { 10,3600,1080,10,15,1,0, 2,35,-500,4},
   { 11,3600, 720,70,45,0,1,11,30,-600,2},
   { 12,2880,   0,30,75,0,0, 2,40,-300,2},
   { 13,2880, 360,10, 5,1,0, 2,35, 400,3},
   { 13,2160,   0,50,25,1,0,14,35,-600,3},
   { 14,2520,   0,60,15,1,0, 2,10,-400,3},
   { 15,1080,   0,30,15,0,1,14,35,-700,2},
   { 15,2880,   0,50,65,1,0, 2, 5,-300,2},
   { 16,2160,   0,50, 5,0,0, 2,45, 700,4},
   { 17,2880,   0,50,15,0,0, 2,40,-700,2},
   { 17,3600,1080,50, 5,1,0,11,25,-700,5},
   { 18,2880,   0,60,25,1,0,11,45, 400,2},
   { 18,3240,1800,20, 5,0,0, 2,45,-100,4},
   { 19,3600, 720,60,45,1,0, 5,45, 500,1},
   // gv124
   { 20,2880, 360,10,45,0,0, 2,45,   0,2},
   { 21,3240,   0,40,65,0,0, 2,45, 500,2},
   { 22,1440, 720,70, 5,1,0, 2,20,   0,0},
   { 23,2880,1800,20,15,1,0, 8,30,-100,1},
   { 24,2880,2160,70,65,0,1, 2,40, 600,0},
   { 25,3600,   0,70,25,1,0,11,45, 700,2},
   { 25,3240,   0,50,75,0,1, 2,35,-200,1},
   { 26,3240,   0,30,15,1,0, 5,40, 300,3},
   { 27,2520, 360,60,55,0,1, 8,35,-300,3},
   { 27,3600,   0,30,55,1,0, 2,45,   0,4},
   { 28,2880, 720,70,45,0,1, 8,45,   0,3},
   { 28,3600,   0,50, 5,1,0, 5,35,-500,5},
   { 29,3600, 360,70,35,0,0, 2,45, 600,2},
   { 29,3240,   0,70, 5,1,1, 8,45,-200,2},
   // gv125
   { 30,3600,1440,60,45,0,1,14,45, 500,2},
   { 30,3240, 720,50,25,0,1, 2,35,-300,2},
   { 31,2160, 720,60, 5,1,1,11,45,-700,1},
   { 31,1440, 720,20, 5,0,0, 2,40,-200,1},
   { 32,1800, 720,70,65,1,0, 2,45, 100,1},
   { 32,3600, 360,70,45,0,0,11,45, 600,2},
   { 33,1800,1080,70,55,0,1,14,45,-600,2},
   { 34,3600,1440,40,65,0,0, 2,40,-600,3},
   { 35,3600,   0,50,15,0,0, 2,30,-200,2},
   { 35,2520, 720,60,55,0,1,11,40,-500,2},
   { 36,1800,1080,40, 5,0,0, 2,40,-700,2},
   { 36,2880,1080,10, 5,1,0, 8,40, 500,1},
   { 38,2160, 360,40,75,1,0, 2,40, 300,2},
   { 39,2520,   0,60,55,0,0, 2,35,-500,4},
   { 39,3240,1080,10,65,1,0, 8,40,   0,3},
   // gv126
   { 41,2520, 360, 0, 5,1,0,14,40,-300,4},
   { 41,3600, 360,40,35,1,0, 2,40,-500,3},
   { 42,2520,1440, 0,25,1,0,11,40,-400,3},
   { 42,3600, 360,70,15,0,0, 2,25, 100,3},
   { 43,3240,1080,30,15,1,0, 2,35, 400,4},
   { 44,2160, 360,40,35,0,0, 2,40,-300,3},
   { 45,3240,1080,50,55,0,1, 2,45,-400,4},
   { 46,1800,   0,10,25,0,1,11,45, 200,3},
   { 47,2160, 360,40,15,0,0, 2,40, 300,1},
   { 47,3600,1080,50,65,1,0, 5,40,-500,2},
   { 48,3600, 720,60,25,1,0, 2,30,-600,0},
   { 48,2520, 720,10,15,0,1,11,35,   0,2},
   { 49,2880, 360,60,55,0,0, 2,20,-400,1},
   // gv127
   { 50,3240, 360,40,15,0,0, 2,45, 700,1},
   { 51,3600, 360,30, 5,1,0, 5,30, 700,1},
   { 51,2160, 360,20, 5,1,1, 2,40,-500,2},
   { 52,2160,1080,60, 5,0,1, 2,25,-300,1},
   { 52,1800, 360,10,15,0,1, 5,45,-700,3},
   { 53,1440,   0, 0, 5,1,0, 5,35,-400,2},
   { 53,2880, 360,60,15,0,0, 2,40,-700,2},
   { 54,2880,1080,60, 5,0,0, 2,40, 200,2},
   { 55,2520,1440,50,25,0,0, 8,45,-600,1},
   { 55,3240, 360,60,35,1,0,14,45,-100,3},
   { 56,3600, 360,40,35,1,0, 5,35, 200,3},
   { 56,2880, 360,60,75,0,0,11,45,-700,2},
   { 57,1440,   0,40,15,1,0, 8,40, 400,3},
   { 57,3600,2160,60, 5,1,0, 2,40, 400,4},
   { 58,3600, 360,40,15,1,0, 2,40, 400,3},
   { 59,1800,   0,60,25,1,0, 5,30,-300,2},
   { 59,3240,2520, 0, 5,1,1, 2,35,-700,1},
   // gv128
   { 60,3600,   0,50,15,0,0, 2,45,   0,4},
   { 60,2520,1800,40,15,1,0, 5,40,-700,1},
   { 61,2520,1080, 0, 5,1,0, 2,30,-100,5},
   { 63,3600, 720,40, 5,0,0, 2,40, 300,4},
   { 63,3240, 360,60,35,1,0, 8,35, 400,3},
   { 65,1800,1080,20,35,1,0, 8,45, 400,4},
   { 66,3600,1800,20,25,1,0, 2,15, 500,3},
   { 67, 720,   0,50,15,1,0, 2,45, 600,3},
   { 68,3600,   0,70,55,0,1,11,40, 600,4},
   { 69,2520, 360,60,15,1,1, 2,40,-300,3},
   // gv129
   { 70,3240,   0,50,65,1,0, 2,25,-300,2},
   { 71,2520,1440,30, 5,1,0, 2,25, 300,0},
   { 73,3600,1800,70,55,1,0,14,40,-600,3},
   { 74,3240,   0,10, 5,1,0, 5,40,-300,5},
   { 75,2160,   0,60,35,0,0, 5,45,   0,1},
   { 77,2160,   0,70, 5,1,0, 2,15, 400,1},
   { 77,1440,   0,20, 5,1,0,11,40,-400,2},
   { 78,2520,1800,70,35,0,0, 2,40,-200,1},
   { 78,2160, 720,30,65,1,0, 8,45, 200,2},
   { 79,2880,1440,70,35,1,1, 2,40,-100,1},
   { 79,3600,   0,70,25,0,1,11,35,-700,4},
   // gv130
   { 80,3600, 360,30, 5,0,1, 2,10,-700,1},
   { 80,3240,1800,20,65,1,0, 8,45,-200,2},
   { 81,2520,1080,70,25,1,0, 5,45,-200,1},
   { 82,3600,   0,10,45,1,0, 8,40, 400,2},
   { 82,3240,1080,40, 5,1,0,11,35,-300,3},
   { 83,2880,   0,50,25,1,0,11,35,-400,3},
   { 83,3240,   0,70,65,1,0, 2,15,-600,4},
   { 85,3600, 360,50,35,1,0,11,40,-700,3},
   { 85,2880, 360,30,75,0,1, 2,15,-600,4},
   { 86,2880,1440,30,35,0,0, 2,40,-500,5},
   { 87,2520,   0,30, 5,1,0, 2,20, 600,4},
   { 88,2880,   0,50,55,1,0, 5,35, 100,5},
   // gv131
   { 90,1440,   0,70,15,1,0, 5,25, 300,3},
   { 91,1800,1080,60,15,1,0, 2,15,-300,1},
   { 92,3240,   0,10,25,1,0, 8,45,   0,4},
   { 93,3240, 720,30, 5,0,0, 5,40,-600,1},
   { 94,3600, 360,50,55,0,0, 2,35, 100,0},
   { 95,2880,   0,40,55,1,1, 5,40,-700,0},
   { 96,3240, 720,60,45,1,1, 2,25,-600,1},
   { 96,2880,   0,20, 5,0,1, 8,35, 200,1},
   { 97,2880, 360,60, 5,1,1, 2,45, 700,2},
   { 97,3600, 360,50, 5,0,0,14,45,-200,2},
   { 98,2880, 360,10,35,0,1, 5,45,   0,1},
   { 99,2520,   0,60, 5,0,1, 8,35,-500,0},
   { 99,3600,   0,40,45,1,0, 2,20,-400,2},
   // gv132
   {100,3600,1800,50,75,1,0, 2,45, 600,1},
   {100,2880,1440,20,15,0,1,11,35,   0,1},
   {101,2520,   0,40,65,0,1, 2,15,-500,0},
   {102,2880,   0,60, 5,1,1, 8,45, 400,3},
   {103,2880,1080,60,15,1,0, 2,40,-600,1},
   {103,1080,   0,50, 5,0,1, 5,40,-400,3},
   {104,2880,1080,30,35,1,0,14,45, 700,3},
   {104,1080, 360,60,55,1,0, 2,30,-700,2},
   {105,2160,   0,50,35,1,0, 5,30,-600,2},
   {106,3240, 360,50,75,0,1,11,45,-600,3},
   {106,2880, 720,70,25,1,0, 2,30, 400,3},
   {108,3600,   0,40,25,0,0, 2,40,   0,4},
   // gv133
   {110,3600, 360,70,25,1,1, 2,40, 500,4},
   {111,2160,1080,20,75,0,1,14,45,-200,4},
   {111,3240,1080,70,35,0,1, 8,30, 200,4},
   {112,1440,   0,70,15,1,0, 2,15, 100,2},
   {113,2880,1800, 0,75,1,0, 5,45,-300,2},
   {114,2520,1080,60,65,0,1, 8,30,-700,1},
   {115,3600,2880,60,65,1,0, 5,35, 700,0}
};

CTrade orders;
double pointScale, maxSpreadPoints;
int beforeMinutes, afterMinutes;
bool longEnabled, shortEnabled, visual, testing, dirty;
datetime lastEntry, lastClose, lastRequest, lastModification, retryAfter, lastWarning;
int previousCount = -1;
long tickSerial;
datetime newsTimes[];
datetime newsDay, newsRefresh;
datetime currentHour, weekStart, hourTimes[];
int weekHour = -1;
int active[6], activeCount;
int firstRule[122], lastRule[122];

struct IndicatorValue
{
   int handle;
   long lastTick;
   double value;
};
IndicatorValue rsiCache[15], atrCache[41];
const double bandLow[]  = {0.4,0.6,0.8,1.0,1.2,1.4};
const double bandHigh[] = {0.6,0.8,1.0,1.2,1.4,1.6};

// fu5738. Only one CopyBuffer read per tick, including failed reads.
double ReadIndicator(IndicatorValue &item, const bool rsi, const int period)
{
   if(item.lastTick == tickSerial && item.handle != 0)
      return item.value;
   if(item.handle == 0 || (item.handle == INVALID_HANDLE && tickSerial % 500 == 0))
      item.handle = rsi ? iRSI(_Symbol, PERIOD_M30, period, PRICE_CLOSE)
                        : iATR(_Symbol, PERIOD_M30, period);
   if(item.handle == INVALID_HANDLE)
      return EMPTY_VALUE;
   item.lastTick = tickSerial;
   double value[1];
   item.value = EMPTY_VALUE;
   if(CopyBuffer(item.handle, 0, 0, 1, value) == 1 && MathIsValidNumber(value[0]))
      item.value = value[0];
   return item.value;
}

double VolatilityRatio()
{
   double fast = ReadIndicator(atrCache[5], false, 5);
   double slow = ReadIndicator(atrCache[40], false, 40);
   if(fast == EMPTY_VALUE || slow == EMPTY_VALUE || slow <= 0)
      return EMPTY_VALUE;
   return fast / slow;
}

// fu5762 counts actual bars. Missing sessions do not advance this clock.
int TradingHour()
{
   datetime hour = iTime(_Symbol, PERIOD_H1, 0);
   datetime week = iTime(_Symbol, PERIOD_W1, 0);
   if(hour && week && hour == currentHour && week == weekStart && weekHour >= 0)
      return weekHour;
   currentHour = hour;
   weekStart = week;
   weekHour = -1;
   if(week && TimeCurrent() > week)
      weekHour = CopyTime(_Symbol, PERIOD_H1, week, TimeCurrent(), hourTimes);
   return weekHour;
}

bool BrokerSession()
{
   MqlDateTime now;
   TimeCurrent(now);
   int seconds = now.hour * 3600 + now.min * 60 + now.sec;
   for(uint i = 0; i < 20; i++)
   {
      datetime start, end;
      if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)now.day_of_week, i, start, end))
         return i == 0;
      if(start <= seconds && seconds < end - 5)
         return true;
   }
   return false;
}

bool TradingDay()
{
   MqlDateTime now;
   TimeCurrent(now);
   int minute = now.hour * 60 + now.min;
   return SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_DISABLED
          && now.day_of_week != 0 && now.day_of_week != 6 && minute >= 11 && minute < 1375;
}

// OnTick 0x44e8..0x4b6e. Cache today's calendar for ten minutes.
datetime NewsEnd()
{
   if(InpNewsFilter == NewsOff)
      return 0;
   datetime day = iTime(_Symbol, PERIOD_D1, 0);
   datetime now = TimeCurrent();
   if(!day)
      return 0;
   if(day != newsDay || now - newsRefresh >= 600)
   {
      newsDay = day;
      newsRefresh = now;
      ArrayResize(newsTimes, 0);
      MqlCalendarValue values[];
      int count = CalendarValueHistory(values, day, day + PeriodSeconds(PERIOD_D1));
      for(int i = 0; i < count; i++)
      {
         MqlCalendarEvent event;
         MqlCalendarCountry country;
         if(!CalendarEventById(values[i].event_id, event) ||
            !CalendarCountryById(event.country_id, country) ||
            StringFind(_Symbol, country.currency) < 0)
            continue;
         if((int)event.importance < 4 - (int)InpNewsFilter)
            continue;
         int n = ArraySize(newsTimes);
         if(ArrayResize(newsTimes, n + 1) == n + 1)
            newsTimes[n] = values[i].time;
      }
   }
   for(int i = 0; i < ArraySize(newsTimes); i++)
   {
      datetime end = newsTimes[i] + afterMinutes * 60;
      if(now >= newsTimes[i] - beforeMinutes * 60 && now < end)
         return end;
   }
   return 0;
}

bool ManagedPosition(int index)
{
   return PositionGetSymbol(index) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic;
}

int ManagedCount(datetime &latest)
{
   int count = 0;
   latest = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!ManagedPosition(i))
         continue;
      count++;
      datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
      if(opened > latest)
         latest = opened;
   }
   return count;
}

// fu901 rebuilds both clocks even for exits executed under a different magic.
void RestoreClocks()
{
   if(!HistorySelect(TimeCurrent() - 14 * 86400, TimeCurrent() + 60))
      return;
   long ids[];
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(!deal || HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol ||
         HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_IN ||
         HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagic)
         continue;
      datetime opened = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
      if(opened > lastEntry)
         lastEntry = opened;
      int n = ArraySize(ids);
      if(ArrayResize(ids, n + 1) == n + 1)
         ids[n] = HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   }
   for(int i = total - 1; i >= 0; i--)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(!deal || HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol ||
         HistoryDealGetInteger(deal, DEAL_ENTRY) == DEAL_ENTRY_IN)
         continue;
      long id = HistoryDealGetInteger(deal, DEAL_POSITION_ID);
      bool own = HistoryDealGetInteger(deal, DEAL_MAGIC) == InpMagic;
      for(int j = ArraySize(ids) - 1; j >= 0 && !own; j--)
         own = ids[j] == id;
      if(own)
      {
         lastClose = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
         break;
      }
   }
}

int VolumeDigits(double step)
{
   for(int digits = 0; digits < 8; digits++)
   {
      if(MathAbs(step - MathRound(step)) <= 1e-8)
         return digits;
      step *= 10;
   }
   return 8;
}

// fu5733, fu5754. The volume limit includes all positions and pending orders on the symbol.
double Lots()
{
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double requested = InpFixedLot;
   if(InpLotMode == BalanceLots)
      requested = InpBalancePerLot > 0 ? NormalizeDouble(balance / InpBalancePerLot * 0.01, 2) : 0;
   else if(InpLotMode >= RiskOneHalf)
   {
      double risks[] = {0,0,1.5,2.5,5.0,10.0,15.0,InpCustomRisk,0.15 * InpPropDailyLoss};
      requested = NormalizeDouble(risks[InpLotMode] * 0.01 * balance / 5000.0, 2);
   }
   double used = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(PositionGetSymbol(i) == _Symbol)
         used += PositionGetDouble(POSITION_VOLUME);
   for(int i = OrdersTotal() - 1; i >= 0; i--)
      if(OrderGetTicket(i) && OrderGetString(ORDER_SYMBOL) == _Symbol)
         used += OrderGetDouble(ORDER_VOLUME_CURRENT);
   double minimum = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maximum = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double limit = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_LIMIT);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double remaining = (limit == 0 ? maximum : limit) - used;
   if(maximum > 0)
      requested = MathMin(requested, maximum);
   requested = MathMax(minimum, requested);
   requested = MathMax(minimum, MathMin(requested, MathMin(maximum, remaining)));
   if(step > 0)
   {
      double rounded = MathRound(requested / step) * step;
      if(MathAbs(rounded - requested) > 1e-7)
         requested = NormalizeDouble(rounded, VolumeDigits(step));
   }
   return requested;
}

bool MarginOK(ENUM_ORDER_TYPE side, double lots, double price)
{
   double margin;
   return OrderCalcMargin(side, _Symbol, lots, price, margin) &&
          margin <= AccountInfoDouble(ACCOUNT_MARGIN_FREE);
}

// fu5743 / fu5744. Check stops against the opposite quote first, then send at the entry quote.
void Place(const bool buy, const MqlTick &quote)
{
   ENUM_ORDER_TYPE side = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double lots = Lots();
   double price = buy ? quote.ask : quote.bid;
   if(!MarginOK(side, lots, price))
      return;
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minimum = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maximum = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(lots < minimum || lots > maximum || step <= 0 || MathAbs(MathRound(lots / step) * step - lots) > 1e-7)
      return;
   datetime latest;
   int count = ManagedCount(latest);
   double limit = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_LIMIT);
   if(count * lots > maximum || (limit > 0 && count * lots > limit))
      return;
   double distance = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double stop = 4200 * pointScale * _Point;
   double target = 500 * pointScale * _Point;
   double bid = quote.bid, ask = quote.ask;
   if(buy && (bid - (bid - stop) <= distance || ask + target - bid <= distance))
      return;
   if(!buy && (bid + stop - ask <= distance || ask - (bid - target) <= distance))
      return;
   datetime now = TimeCurrent();
   if(!BrokerSession() || now - lastRequest < 3 || latest >= now - 60)
      return;
   price = NormalizeDouble(price, _Digits);
   double sl = NormalizeDouble(buy ? price - stop : price + stop, _Digits);
   double tp = NormalizeDouble(buy ? price + target : price - target, _Digits);
   if(_Point <= 0 || price <= 0 || sl <= 0)
      return;
   lots = NormalizeDouble(MathFloor(lots / step + 1e-8) * step, VolumeDigits(step));
   lots = MathMax(minimum, MathMin(lots, maximum));
   double required = distance + SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) * _Point;
   if(MathAbs(price - sl) < required || (tp > 0 && MathAbs(price - tp) < required))
      return;
   if(!MarginOK(side, lots, price))
      return;
   lastRequest = now;
   if(!orders.PositionOpen(_Symbol, side, MathMin(lots, 100000.0), price, sl, tp, InpComment))
      PrintFormat("%s failed: retcode=%u (%s)", buy ? "Buy" : "Sell",
                  orders.ResultRetcode(), orders.ResultRetcodeDescription());
}

double SnapStop(double price, double tickSize, bool buy)
{
   double steps = buy ? MathFloor(price / tickSize + 1e-9) : MathCeil(price / tickSize - 1e-9);
   return NormalizeDouble(steps * tickSize, _Digits);
}

// OnTick 0x35b1..0x43f6. The first stop test uses the entry-side quote.
// fu5778 explicitly writes zero into the TP field of the modification request.
void Trail(const bool buy, const MqlTick &quote)
{
   datetime now = TimeCurrent();
   if(now < retryAfter || !BrokerSession() || _Point <= 0)
      return;
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0)
      tickSize = _Point;
   double stop = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double freeze = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   double market = buy ? quote.bid : quote.ask;
   double initial = buy ? quote.ask : quote.bid;
   if(market <= 0 || initial <= 0)
      return;
   double sign = buy ? 1.0 : -1.0;
   double trigger = NormalizeDouble(initial - sign * (100 * pointScale * _Point), _Digits);
   double lock = 50 * pointScale * _Point;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!ManagedPosition(i) || (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) != buy)
         continue;
      double sl = PositionGetDouble(POSITION_SL);
      double tp = PositionGetDouble(POSITION_TP);
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      ulong ticket = (ulong)PositionGetInteger(POSITION_TICKET);
      if(sl != 0 && sign * (trigger - (sl - sign * lock)) <= 0)
         continue;
      if(sign * (trigger - (entry + sign * stop)) <= 0)
         continue;
      if(freeze > 0 && ((sl > 0 && sign * (market - sl) <= freeze) ||
                        (tp > 0 && sign * (tp - market) <= freeze)))
         continue;
      double proposed = SnapStop(trigger + sign * lock, tickSize, buy);
      double bound = SnapStop(market - sign * (MathMax(stop, freeze) + tickSize), tickSize, buy);
      double next = buy ? MathMin(proposed, bound) : MathMax(proposed, bound);
      if((buy && next <= 0) || (sl > 0 && sign * (next - (sl + sign * tickSize * 0.5)) <= 0))
         continue;
      if(!testing && now <= lastModification)
         return;
      lastModification = now;
      if(!orders.PositionModify(ticket, next, 0) && orders.ResultRetcode() != TRADE_RETCODE_NO_CHANGES)
      {
         retryAfter = now + (orders.ResultRetcode() == TRADE_RETCODE_MARKET_CLOSED ? 300 : 2);
         if(now - lastWarning >= 60)
         {
            lastWarning = now;
            PrintFormat("Trailing %s modify rejected: retcode=%u (%s) newSL=%s",
                        buy ? "BUY" : "SELL", orders.ResultRetcode(),
                        orders.ResultRetcodeDescription(), DoubleToString(next, _Digits));
         }
      }
   }
}

// fu5766 / fu5767. The start shift and lookback are in M30 bars.
double TriggerPrice(const Setup &rule, bool high)
{
   int index = high ? iHighest(_Symbol, PERIOD_M30, MODE_HIGH, rule.bars, rule.shift)
                    : iLowest(_Symbol, PERIOD_M30, MODE_LOW, rule.bars, rule.shift);
   if(index < 0)
      return EMPTY_VALUE;
   double level = high ? iHigh(_Symbol, PERIOD_M30, index) : iLow(_Symbol, PERIOD_M30, index);
   if(level <= 0)
      return EMPTY_VALUE;
   return level + (high ? 1 : -1) * rule.offset * pointScale * _Point;
}

void Evaluate(const Setup &rule, int hour, const MqlTick &quote)
{
   datetime now = TimeCurrent();
   if(now <= lastEntry + 300 || (lastClose && now < lastClose + 300))
      return;
   if(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) >= maxSpreadPoints)
      return;
   int seconds = (int)(now - currentHour) + (hour - rule.hour) * 3600;
   if(seconds <= rule.startSecond || seconds >= rule.endSecond)
      return;
   double rsi = ReadIndicator(rsiCache[rule.rsiPeriod], true, rule.rsiPeriod);
   if(rsi == EMPTY_VALUE)
      return;
   bool oversold = rsi < rule.threshold;
   bool overbought = rsi > 100 - rule.threshold;
   bool buy = longEnabled && (rule.momentum ? overbought : oversold);
   bool sell = shortEnabled && (rule.momentum ? oversold : overbought);
   if(!buy && !sell)
      return;
   bool high = buy != (bool)rule.reverse;
   double level = TriggerPrice(rule, high);
   if(level == EMPTY_VALUE || (high ? quote.bid <= level : quote.ask >= level))
      return;
   double ratio = VolatilityRatio();
   if(ratio <= bandLow[rule.atrBand] || ratio >= bandHigh[rule.atrBand])
      return;
   Place(buy, quote);
}

void CheckEntries(const MqlTick &quote)
{
   activeCount = 0;
   if(TimeCurrent() < (datetime)0x5c2aad81 || !TradingDay() || NewsEnd() != 0)
      return;
   int hour = TradingHour();
   if(hour < 1 || hour > 120)
      return;
   for(int i = firstRule[hour]; i < lastRule[hour]; i++)
   {
      if(hour > setups[i].hour + setups[i].endSecond / 3600)
         continue;
      if(visual && activeCount < 6)
         active[activeCount++] = i;
      Evaluate(setups[i], hour, quote);
   }
}

int OnInit()
{
   testing = MQLInfoInteger(MQL_TESTER) != 0;
   visual = !MQLInfoInteger(MQL_OPTIMIZATION) && (!testing || MQLInfoInteger(MQL_VISUAL_MODE));
   if(!SymbolSelect(_Symbol, true))
      Print("Warning: SymbolSelect failed for ", _Symbol);
   orders.SetExpertMagicNumber(InpMagic);
   orders.SetTypeFillingBySymbol(_Symbol);
   orders.SetMarginMode();
   string symbol = _Symbol;
   StringToUpper(symbol);
   pointScale = 1;
   if(StringFind(symbol, "JPY") < 0)
   {
      if(_Digits == 1) pointScale = 0.1;
      if(_Digits == 3) pointScale = 10;
   }
   maxSpreadPoints = MathRound(InpMaxSpread * 100) * pointScale;
   beforeMinutes = (int)MathRound(InpHoursBefore * 60);
   afterMinutes = (int)MathRound(InpHoursAfter * 60);
   longEnabled = InpTradeSide == BothDirections || InpTradeSide == LongOnly;
   shortEnabled = InpTradeSide == BothDirections || InpTradeSide == ShortOnly;
   RestoreClocks();
   for(int hour = 1; hour <= 120; hour++)
   {
      int begin = 0;
      while(begin < ArraySize(setups) && setups[begin].hour < hour - 1)
         begin++;
      firstRule[hour] = begin;
      while(begin < ArraySize(setups) && setups[begin].hour <= hour)
         begin++;
      lastRule[hour] = begin;
   }
   if(visual)
      InitDisplay();
   return INIT_SUCCEEDED;
}

void OnTick()
{
   tickSerial++;
   datetime latest;
   int count = ManagedCount(latest);
   if(previousCount > count)
   {
      lastClose = TimeCurrent();
      Print("Position closed - no new orders until ", TimeToString(lastClose + 300, TIME_DATE | TIME_SECONDS));
   }
   if(latest > lastEntry)
      lastEntry = latest;
   previousCount = count;
   MqlTick quote;
   if(!SymbolInfoTick(_Symbol, quote))
      return;
   if(count > 0)
   {
      Trail(false, quote);
      Trail(true, quote);
   }
   else
      CheckEntries(quote);
   if(visual)
      UpdateDisplay(count);
}

void OnDeinit(const int reason)
{
   for(int i = 0; i < ArraySize(rsiCache); i++)
      if(rsiCache[i].handle > 0)
         IndicatorRelease(rsiCache[i].handle);
   for(int i = 0; i < ArraySize(atrCache); i++)
      if(atrCache[i].handle > 0)
         IndicatorRelease(atrCache[i].handle);
   if(visual)
      CloseDisplay();
}

// Command Center. Coordinates use the 344 x 598 design space from fu901.
const string panelName = "IMPG_COMMAND_CENTER";
const color positive = 0x8ed426, negative = 0x6256f0, amber = 0x42b1f4, sky = 0xffb656;
const color ink = 0xf5efec, secondary = 0xcec1ba, muted = 0x94837a, dim = 0x6e5e56;
const string months[] = {"JAN","FEB","MAR","APR","MAY","JUN","JUL","AUG","SEP","OCT","NOV","DEC"};
const string weekdays[] = {"SUN","MON","TUE","WED","THU","FRI","SAT"};
struct Palette
{
   color accent, light, top, bottom, chart, bull, wick;
};
const Palette themes[] =
{
   {0x52b0d6,0x96d8f2,0x1c1513,0x110c0b,0x100b0a,0x488eb0,0x70bcde},
   {0xe0d2ca,0xfcf4f0,0x1c1512,0x110c0a,0x100c0a,0xae9e96,0xe8dcd6},
   {0x8cc934,0xcaeea0,0x15160d,0x0d0d08,0x0d0d08,0x628a1e,0x98cc48},
   {0xff9462,0xffceb4,0x22130f,0x150b09,0x140b09,0xce683a,0xfaa070}
};
Palette theme;
CCanvas canvas;
bool panelReady;
double scale, peakEquity, worstDD;
uint lastFrame;
int displayedCount = -1;
datetime since, calendarEnd;
string stateLabel, stateDetail;
color stateColor;
bool sessionOpen, spreadOK, cooling;
double regime;
MqlTick priceTick;

struct TradeRecord
{
   long id;
   datetime opened, closed;
   double entry, exit, profit, volume;
   bool buy;
};
TradeRecord completed[], outstanding[];
int processedDeals, wins, losses, streak;
double gain, loss, todayProfit, curve[];
datetime profitDay;

string Decimal(double amount, int places = 2)
{
   string text = DoubleToString(MathAbs(amount), places);
   int dot = StringFind(text, ".");
   if(dot < 0)
      dot = StringLen(text);
   for(int i = dot - 3; i > 0; i -= 3)
      text = StringSubstr(text, 0, i) + "," + StringSubstr(text, i);
   return (amount < 0 ? "-" : "") + text;
}

string Cash(double amount, bool sign = false)
{
   string prefix = amount < -0.005 ? "-" : (sign && amount > 0.005 ? "+" : "");
   return prefix + "$" + Decimal(MathAbs(amount));
}

string Duration(int seconds)
{
   if(seconds >= 86400)
      return StringFormat("%dd %02dh", seconds / 86400, seconds / 3600 % 24);
   if(seconds >= 3600)
      return StringFormat("%dh %02dm", seconds / 3600, seconds / 60 % 60);
   if(seconds >= 60)
      return StringFormat("%dm %02ds", seconds / 60, seconds % 60);
   return StringFormat("%ds", MathMax(0, seconds));
}

color SignedColor(double value)
{
   if(value < -0.005) return negative;
   if(value > 0.005) return positive;
   return secondary;
}

// fu5794 interpolates in MQL's BGR color space.
color Blend(color a, color b, double fraction)
{
   double v = MathMax(0, MathMin(1, fraction));
   uint result = 0;
   for(int shift = 0; shift < 24; shift += 8)
   {
      double from = (a >> shift) & 255;
      double to = (b >> shift) & 255;
      result |= (uint)MathRound(from * (1 - v) + to * v) << shift;
   }
   return (color)result;
}

int Px(double units)
{
   return (int)MathRound(units * scale);
}

color BaseColor(int y)
{
   color c = Blend(theme.top, theme.bottom, (double)y / (canvas.Height() - 1));
   if(y < Px(56))
      c = Blend(c, theme.accent, 0.05 * (1.0 - (double)y / Px(56)));
   return c;
}

// fu5840. Source-over composition preserves the translucent panel background.
void Tint(int x, int y, color c, double opacity)
{
   if(x < 0 || y < 0 || x >= canvas.Width() || y >= canvas.Height() || opacity <= 0)
      return;
   uint old = canvas.PixelGet(x, y);
   double source = MathMin(opacity, 1.0);
   double alpha = source + (old >> 24) / 255.0 * (1 - source);
   color base = (color)(((old & 255) << 16) | (old & 0xff00) | ((old >> 16) & 255));
   color mix = Blend(base, c, source / alpha);
   canvas.PixelSet(x, y, ColorToARGB(mix, (uchar)MathRound(alpha * 255)));
}

void Glow(double x, double y, double radius, color c, double amount)
{
   int r = Px(radius), cx = Px(x), cy = Px(y);
   for(int i = -r; i <= r; i++)
      for(int j = -r; j <= r; j++)
      {
         double distance = (double)(i*i + j*j) / (r*r);
         if(distance < 1)
            Tint(cx + i, cy + j, c, amount * MathPow(1 - MathSqrt(distance), 2));
      }
}

void Strip(double x1, double x2, double y, color c, double strength)
{
   int start = Px(x1), end = Px(x2), row = Px(y);
   for(int x = start; x < end; x++)
      Tint(x, row, c, strength * MathSin(M_PI * (x - start) / (end - start)));
}

void Box(double x, double y, double width, double height, double radius,
         color fill, double opacity, bool edge = false)
{
   int left = Px(x), right = Px(x + width) - 1;
   int top = Px(y), bottom = Px(y + height) - 1;
   double r = radius * scale;
   for(int row = top; row <= bottom; row++)
   {
      double dy = MathMax(0, r - 0.5 - MathMin(row - top, bottom - row));
      double cut = r - MathSqrt(MathMax(0, r*r - dy*dy));
      int inset = (int)MathRound(cut);
      color bg = BaseColor(row);
      color c = Blend(bg, fill, opacity);
      color border = Blend(bg, clrWhite, 0.075);
      bool cap = row == top || row == bottom;
      canvas.LineHorizontal(left + inset, right - inset, row,
                            ColorToARGB(edge && cap ? border : c, 247));
      if(edge && !cap)
      {
         canvas.PixelSet(left + inset, row, ColorToARGB(border, 247));
         canvas.PixelSet(right - inset, row, ColorToARGB(border, 247));
      }
   }
}

void Dot(double x, double y, double radius, color c, bool light = true)
{
   if(light)
      Glow(x, y, radius * 3, c, 0.55);
   int r = Px(radius);
   for(int i = -r; i <= r; i++)
      for(int j = -r; j <= r; j++)
         Tint(Px(x) + i, Px(y) + j, c, r + 0.5 - MathSqrt(i*i + j*j));
}

void Triangle(double x, double y, double size, bool up, color c)
{
   int cx = Px(x), cy = Px(y), dx = Px(size), dy = Px(size * 0.8) * (up ? 1 : -1);
   canvas.FillTriangle(cx - dx, cy + dy, cx + dx, cy + dy, cx, cy - dy, ColorToARGB(c));
}

void PaintBase()
{
   canvas.Erase(0);
   int w = canvas.Width(), h = canvas.Height();
   double radius = scale * 12;
   for(int y = 0; y < h; y++)
   {
      color c = BaseColor(y);
      color border = Blend(c, theme.accent, 0.38 - 0.26*y/(h - 1));
      double dy = MathMax(0, radius - 0.5 - MathMin(y, h - 1 - y));
      int clip = (int)MathRound(radius - MathSqrt(radius*radius - dy*dy));
      uint line = ColorToARGB(border, 247);
      canvas.LineHorizontal(clip, w - 1 - clip, y,
                            (y == 0 || y == h-1) ? line : ColorToARGB(c, 247));
      canvas.PixelSet(clip, y, line);
      canvas.PixelSet(w - 1 - clip, y, line);
   }
   Glow(30, 28, 44, theme.accent, 0.14);
   Strip(14, 330, 56, theme.accent, 0.7);
   int cx = Px(30), cy = Px(28), dx = Px(10), dy = Px(12);
   canvas.FillTriangle(cx, cy - dy, cx - dx, cy, cx, cy, ColorToARGB(theme.light));
   canvas.FillTriangle(cx, cy - dy, cx + dx, cy, cx, cy, ColorToARGB(theme.accent));
   canvas.FillTriangle(cx, cy + dy, cx - dx, cy, cx, cy, ColorToARGB(Blend(theme.accent, clrBlack, 0.28)));
   canvas.FillTriangle(cx, cy + dy, cx + dx, cy, cx, cy, ColorToARGB(Blend(theme.accent, clrBlack, 0.52)));
   Box(14,96,316,74,10,clrWhite,0.028,true);
   Box(14,177,316,56,10,clrWhite,0.028,true);
   Box(14,240,316,140,10,clrWhite,0.028,true);
   Box(14,387,316,180,10,clrWhite,0.028,true);
}

// fu5850..5852. Tracking and font sizes are rounded separately.
int Label(double x, double y, string value, color c, double size, uint weight = 8,
          int align = 0, double tracking = 0, string font = "Segoe UI")
{
   canvas.FontSet(font, MathMax(6, Px(size)), weight);
   int space = Px(tracking);
   int width = 0, n = StringLen(value);
   if(!space)
      width = canvas.TextWidth(value);
   else
      for(int i = 0; i < n; i++)
         width += canvas.TextWidth(StringSubstr(value, i, 1)) + (i < n - 1 ? space : 0);
   int left = Px(x) - align * width / 2;
   if(!space)
      canvas.TextOut(left, Px(y), value, ColorToARGB(c), TA_VCENTER);
   else
   {
      for(int i = 0; i < n; i++)
      {
         string ch = StringSubstr(value, i, 1);
         canvas.TextOut(left, Px(y), ch, ColorToARGB(c), TA_VCENTER);
         left += canvas.TextWidth(ch) + space;
      }
   }
   return width;
}

void Header()
{
   MqlDateTime dt;
   TimeCurrent(dt);
   int width = Label(50,23,"IMPERION",ink,17,10,0,2,"Palatino Linotype");
   Label(59 + width/scale,23,"GOLD",theme.accent,17,10,0,2,"Palatino Linotype");
   Label(51,42,"ALGORITHMIC XAU ENGINE",muted,7,8,0,1.6);
   Label(328,22,StringFormat("%02d:%02d:%02d",dt.hour,dt.min,dt.sec),secondary,13,8,2);
   Label(328,42,weekdays[dt.day_of_week] + StringFormat("  %02d.%02d.%04d",dt.day,dt.mon,dt.year),
         muted,7,8,2,0.9);
   Box(14,63,316,26,13,stateColor,0.10);
   Strip(27,317,63,stateColor,0.45);
   Dot(29,76,3.3,stateColor);
   Label(41,76,stateLabel,Blend(stateColor,clrWhite,0.16),8.5,10,0,1.6);
   Label(316,76,stateDetail,secondary,8,5,2);
}

void QuoteCard()
{
   double bid = priceTick.bid, ask = priceTick.ask;
   double open = iOpen(_Symbol, PERIOD_D1, 0);
   double change = open > 0 ? 100 * (bid - open) / open : 0;
   int width = Label(26,110,_Symbol,ink,10.5,10);
   Label(26 + width/scale + 6,110,"·  " + StringSubstr(EnumToString(_Period),7),muted,9);
   width = Label(317,110,Decimal(ask,_Digits),secondary,9.5,8,2);
   Label(311 - width/scale,110,"ASK",muted,7,10,2,1.2);
   width = Label(26,135,Decimal(bid,_Digits),ink,25);
   Label(33 + width/scale,140,"BID",dim,7,10,0,1.2);
   color sign = change >= 0 ? positive : negative;
   string pct = StringFormat("%+.2f%%",change);
   double badge = change >= 0 ? 266 : 268;
   Box(badge,125,318-badge,20,10,sign,0.14);
   Triangle(badge+11,135,3.6,change >= 0,sign);
   Label(badge+19,136,pct,sign,8.5,10);
   Label(26,158,"SPREAD",muted,7,10,0,1.2);
   double spread = (double)SymbolInfoInteger(_Symbol,SYMBOL_SPREAD);
   Label(76,158,IntegerToString((int)spread)+" pt",secondary,8.5);
   Label(317,158,"LIMIT " + IntegerToString((int)maxSpreadPoints), muted,7,10,2,0.6);
   double ratio = maxSpreadPoints > 0 ? MathMin(1, spread/maxSpreadPoints) : 1;
   color c = ratio < 0.6 ? positive : (ratio < 0.9 ? amber : negative);
   Box(126,157,151,4,2,clrWhite,0.09);
   if(ratio > 0)
      Box(126,157,151*ratio,4,2,c,0.92);
   Dot(126+151*ratio,159,2.6,c);
}

void AccountCard()
{
   double margin = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   double total = AccountInfoDouble(ACCOUNT_PROFIT), floating = 0;
   for(int i = PositionsTotal()-1; i >= 0; i--)
      if(ManagedPosition(i))
         floating += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   string titles[] = {"BALANCE","EQUITY","FLOATING P/L"};
   string values[] = {Cash(AccountInfoDouble(ACCOUNT_BALANCE)), Cash(AccountInfoDouble(ACCOUNT_EQUITY)), Cash(total,true)};
   string captions[] = {"FREE "+Cash(AccountInfoDouble(ACCOUNT_MARGIN_FREE)),
                        "MARGIN LVL "+(margin > 0 ? Decimal(margin,0)+"%" : "—"),
                        displayedCount > 0 ? "EA "+Cash(floating,true) : "NO EXPOSURE"};
   for(int i = 0; i < 3; i++)
   {
      double x = 26 + i * 105;
      if(i > 0)
         canvas.LineVertical(Px(x - 12),Px(187),Px(222),ColorToARGB(0x2c2725));
      Label(x,190,titles[i],muted,6.8,10,0,1.1);
      Label(x,203,values[i],i == 2 ? SignedColor(total) : ink,12.5);
      Label(x,219,captions[i],muted,6.5,8,0,0.6);
   }
}

int Elapsed(const Setup &rule)
{
   return (int)(TimeCurrent() - currentHour) + (weekHour - rule.hour) * 3600;
}

void SetState(string title, string detail, color c)
{
   stateLabel = title;
   stateDetail = detail;
   stateColor = c;
}

void ReadState()
{
   datetime now = TimeCurrent();
   sessionOpen = BrokerSession();
   calendarEnd = NewsEnd();
   spreadOK = SymbolInfoInteger(_Symbol,SYMBOL_SPREAD) < maxSpreadPoints;
   datetime unlock = MathMax(lastEntry, lastClose) + 300;
   cooling = unlock > now;
   regime = VolatilityRatio();
   if(!testing && (!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED)))
      SetState("AUTOTRADING OFF","Enable Algo Trading to resume",negative);
   else if(!longEnabled && !shortEnabled)
      SetState("TRADING DISABLED","Both entry sides switched off",negative);
   else if(SymbolInfoInteger(_Symbol,SYMBOL_TRADE_MODE) == SYMBOL_TRADE_MODE_DISABLED)
      SetState("TRADING DISABLED","Symbol disabled by broker",negative);
   else if(!sessionOpen)
      SetState("MARKET CLOSED","Waiting for the "+_Symbol+" session",muted);
   else if(displayedCount > 0)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
         if(ManagedPosition(i))
         {
            bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
            SetState("IN POSITION",(buy ? "BUY  " : "SELL  ")+Decimal(PositionGetDouble(POSITION_VOLUME))+
                     " @ "+Decimal(PositionGetDouble(POSITION_PRICE_OPEN), _Digits),buy ? positive : negative);
            break;
         }
   }
   else if(!TradingDay())
   {
      MqlDateTime dt;
      TimeCurrent(dt);
      SetState("ROLLOVER PAUSE",dt.day_of_week % 6 == 0 ? "Weekend - entries resume Monday" :
               "No new entries 22:55 - 00:10 server",amber);
   }
   else if(calendarEnd > now)
      SetState("NEWS SHIELD","Blackout until "+TimeToString(calendarEnd,TIME_MINUTES)+" server",amber);
   else if(cooling)
      SetState("COOLDOWN","Next entry allowed in "+Duration((int)(unlock-now)),amber);
   else
   {
      int windows = 0, nearest = INT_MAX;
      for(int i = 0; i < activeCount; i++)
      {
         Setup rule = setups[active[i]];
         int elapsed = Elapsed(rule);
         if(elapsed <= rule.startSecond)
            nearest = MathMin(nearest, rule.startSecond - elapsed);
         else if(elapsed < rule.endSecond)
            windows++;
      }
      if(windows > 0)
         SetState("ARMED",IntegerToString(windows)+(windows == 1 ? " detection window live" :
                  " detection windows live"),positive);
      else if(nearest < INT_MAX)
         SetState("ARMED","Detection window opens in "+Duration(nearest),positive);
      else if(currentHour > 0)
         SetState("SCANNING","Next evaluation cycle in "+Duration((int)(currentHour+3600-now)),sky);
      else
         SetState("SCANNING","Synchronising history",sky);
   }
}

void Chip(double x, double width, string text, bool enabled)
{
   color c = enabled ? positive : muted;
   Box(x,278,width,20,10,c,enabled ? 0.14 : 0.075);
   Dot(x + 13,288,2.4,enabled ? c : dim,enabled);
   Label(x + 21,288,text,enabled ? Blend(c,clrWhite,0.35) : muted,7.5,10);
}

// fu5877 records RSI direction separately from ATR and side eligibility.
int SignalDirection(const Setup &rule, double rsi)
{
   if(rsi == EMPTY_VALUE)
      return 0;
   if(rsi < rule.threshold)
      return rule.momentum ? -1 : 1;
   if(rsi > 100-rule.threshold)
      return rule.momentum ? 1 : -1;
   return 0;
}

bool SignalReady(const Setup &rule, int direction, bool buy)
{
   return regime > bandLow[rule.atrBand] && regime < bandHigh[rule.atrBand] &&
          (buy ? longEnabled && direction == 1 : shortEnabled && direction == -1);
}

void TriggerText(double x, double y, bool high, bool buy, double level, bool ready)
{
   color c = buy ? positive : negative;
   if(!ready)
      c = Blend(c,muted,0.65);
   Triangle(x + 4,y,3.3,high,c);
   string text = (buy ? "BUY" : "SELL") + (high ? " > " : " < ") + Decimal(level,_Digits);
   int w = Label(x+12,y,text,c,8.5);
   double distance = level - (high ? priceTick.bid : priceTick.ask);
   string delta = (distance >= 0 ? "+" : "") + Decimal(distance);
   Label(x+17+w/scale,y,delta,dim,8);
}

void SignalRow(const Setup &rule, int index)
{
   double y = 318.4 + index * 36;
   if(index > 0)
      Strip(26,317,y-10,clrWhite,0.09);
   Box(26,y-8,31,16,4,theme.accent,0.17);
   Label(41.5,y,StringFormat("SIG %02d",index+1),theme.light,7.5,10,1);
   int elapsed = Elapsed(rule);
   if(elapsed <= rule.startSecond)
      Label(65.6,y,"OPENS IN "+Duration(rule.startSecond-elapsed),amber,7.8,10);
   else if(elapsed >= rule.endSecond)
      Label(65.6,y,"WINDOW CLOSED",muted,7.8,10);
   else
      Label(65.6,y,"DETECTING · "+Duration(rule.endSecond-elapsed)+" LEFT",positive,7.8,10);
   bool atrOK = regime > bandLow[rule.atrBand] && regime < bandHigh[rule.atrBand];
   int w = Label(317,y,regime != EMPTY_VALUE ? "ATR "+Decimal(regime) : "ATR OFF",
                 atrOK ? positive : negative,8,8,2);
   double rsi = ReadIndicator(rsiCache[rule.rsiPeriod],true,rule.rsiPeriod);
   int direction = SignalDirection(rule,rsi);
   color rsiColor = direction == 1 ? positive : (direction == -1 ? negative : amber);
   Label(307-w/scale,y,rsi == EMPTY_VALUE ? "RSI OFF" :
         StringFormat("RSI(%d) %.1f",rule.rsiPeriod,rsi),rsiColor,8,8,2);
   double upper = TriggerPrice(rule,true), lower = TriggerPrice(rule,false);
   if(upper == EMPTY_VALUE || lower == EMPTY_VALUE)
      Label(26,y+16,"Trigger levels loading...",muted,8,5);
   else
   {
      bool buyHigh = !rule.reverse;
      TriggerText(26,y+16,true,buyHigh,upper,SignalReady(rule,direction,buyHigh));
      TriggerText(173.6,y+16,false,!buyHigh,lower,SignalReady(rule,direction,!buyHigh));
   }
}

void PositionRow()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!ManagedPosition(i))
         continue;
      bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double volume = PositionGetDouble(POSITION_VOLUME);
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double now = PositionGetDouble(POSITION_PRICE_CURRENT);
      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      bool locked = sl > 0 && (buy ? sl > open : sl < open);
      color c = buy ? positive : negative;
      Box(26,311,38,18,5,c,0.15);
      Label(45,320,buy ? "BUY" : "SELL",c,8,10,1);
      Label(72,320,Decimal(volume)+" LOT  @  "+Decimal(open,_Digits),ink,10);
      Label(317,320,Cash(profit,true),SignedColor(profit),11,10,2);
      Label(26,340,(locked ? "TRAIL " : "SL ")+Decimal(sl,_Digits),locked ? positive : negative,8.5);
      Label(172,340,"OPEN "+Decimal(open,_Digits),secondary,8.5,8,1);
      Label(317,340,tp > 0 ? "TP "+Decimal(tp,_Digits) : "TRAILING  ·  NO TP",positive,8.5,8,2);
      double target = tp > 0 ? tp : now;
      double span = MathMax(_Point, MathAbs(target - sl));
      double portion = MathMin(1, MathAbs(now - sl) / span);
      Box(26,349,291,4,2,clrWhite,0.08);
      Box(26,349,291*portion,4,2,c,0.85);
      Dot(26+291*portion,351,3,c);
      string detail = locked ? "STOP LOCKS  "+Decimal(MathAbs(sl-open),_Digits) :
                      "Stop managed by the trailing engine";
      Label(172,365,detail,secondary,8.5,10,1);
      break;
   }
}

void StrategyCard()
{
   Label(26,253,"STRATEGY ENGINE",muted,7.5,10,0,1.4);
   if(regime != EMPTY_VALUE)
   {
      color c = regime < 0.8 ? sky : (regime > 1.2 ? amber : positive);
      string status = regime < 0.8 ? "CALM" : (regime > 1.2 ? "EXPANDING" : "BALANCED");
      int width = Label(317,253,Decimal(regime)+"x",theme.accent,10.5,10,2);
      width += Label(310-width/scale,253,status,c,7,10,2,1.4);
      Label(303-width/scale,253,"VOL REGIME",muted,7,10,2,1.4);
      double value = MathMin(1,regime * 0.5);
      Box(26,267,291,4,2,clrWhite,0.09);
      for(int x = 0; x < Px(291*value); x++)
      {
         color fill = Blend(theme.accent,c,(double)x/Px(291*value));
         canvas.LineVertical(Px(26)+x,Px(267),Px(271)-1,ColorToARGB(Blend(fill,theme.bottom,0.14)));
      }
      for(int i = 1; i < 10; i++)
      {
         int x = Px(26 + i * 29.1);
         canvas.LineVertical(x,Px(267),Px(271)-1,ColorToARGB(theme.bottom));
      }
      canvas.LineVertical(Px(171.5),Px(264),Px(274),ColorToARGB(dim));
      Dot(26+291*value,269,2.8,theme.light);
   }
   Chip(26,55,"SESSION",sessionOpen);
   Chip(85,49,"NEWS",calendarEnd > TimeCurrent());
   Chip(138,54,"SPREAD",spreadOK);
   Chip(196,65,"COOLDOWN",!cooling);
   Chip(265,51,longEnabled ? (shortEnabled ? "2-WAY" : "LONG") : (shortEnabled ? "SHORT" : "NO SIDE"),
        longEnabled || shortEnabled);
   if(displayedCount > 0)
      PositionRow();
   else if(activeCount > 0 && (stateLabel == "SCANNING" || stateLabel == "ARMED"))
   {
      for(int i = 0; i < MathMin(activeCount,2); i++)
         SignalRow(setups[active[i]],i);
   }
   else
   {
      bool scanning = stateLabel == "SCANNING";
      Label(172,334,scanning ? "No signal window open  ·  monitoring" : "Strategy evaluation paused",
            secondary,9.5,8,1);
      string detail = stateDetail;
      if(stateLabel == "ROLLOVER PAUSE") detail = "Daily rollover filter 22:55 - 00:10 server";
      if(stateLabel == "COOLDOWN") detail = "Post-trade cooldown  "+Duration((int)(lastClose+300-TimeCurrent()));
      if(stateLabel == "NEWS SHIELD") detail = "News blackout until "+TimeToString(calendarEnd,TIME_MINUTES);
      if(stateLabel == "MARKET CLOSED") detail = "Trading session closed for "+_Symbol;
      Label(172,354,detail,muted,8.5,5,1);
   }
}

// fu5816 / fu5877. Consume completed deals once, matching the entry by position id.
void UpdatePerformance()
{
   if(!HistorySelect(0,TimeCurrent()+86400))
      return;
   int total = HistoryDealsTotal();
   if(total < processedDeals)
   {
      processedDeals = 0;
      wins = losses = streak = 0;
      gain = loss = todayProfit = 0;
      ArrayResize(completed,0);
      ArrayResize(outstanding,0);
      ArrayResize(curve,0);
      ObjectsDeleteAll(0,"IMPV_T");
   }
   datetime day = (datetime)(TimeCurrent()/86400*86400);
   if(profitDay != day)
   {
      profitDay = day;
      todayProfit = 0;
      for(int i = ArraySize(completed)-1; i >= 0 && completed[i].closed >= day; i--)
         todayProfit += completed[i].profit;
   }
   for(int i = processedDeals; i < total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0 || HistoryDealGetString(ticket,DEAL_SYMBOL) != _Symbol)
         continue;
      long side = HistoryDealGetInteger(ticket,DEAL_TYPE);
      if(side != DEAL_TYPE_BUY && side != DEAL_TYPE_SELL)
         continue;
      long id = HistoryDealGetInteger(ticket,DEAL_POSITION_ID);
      datetime timestamp = (datetime)HistoryDealGetInteger(ticket,DEAL_TIME);
      double fee = HistoryDealGetDouble(ticket,DEAL_COMMISSION) + HistoryDealGetDouble(ticket,DEAL_FEE);
      if(HistoryDealGetInteger(ticket,DEAL_ENTRY) == DEAL_ENTRY_IN)
      {
         if(HistoryDealGetInteger(ticket,DEAL_MAGIC) != InpMagic)
            continue;
         int n = ArraySize(outstanding);
         ArrayResize(outstanding,n+1);
         outstanding[n].id = id;
         outstanding[n].opened = timestamp;
         outstanding[n].entry = HistoryDealGetDouble(ticket,DEAL_PRICE);
         outstanding[n].volume = HistoryDealGetDouble(ticket,DEAL_VOLUME);
         outstanding[n].buy = side == DEAL_TYPE_BUY;
         outstanding[n].profit = fee;
         if(!since || timestamp < since)
            since = timestamp;
         continue;
      }
      int pos = ArraySize(outstanding)-1;
      while(pos >= 0 && outstanding[pos].id != id)
         pos--;
      if(pos < 0)
         continue;
      TradeRecord record = outstanding[pos];
      record.closed = timestamp;
      record.exit = HistoryDealGetDouble(ticket,DEAL_PRICE);
      record.profit += fee + HistoryDealGetDouble(ticket,DEAL_PROFIT) + HistoryDealGetDouble(ticket,DEAL_SWAP);
      outstanding[pos].volume -= HistoryDealGetDouble(ticket,DEAL_VOLUME);
      if(outstanding[pos].volume < 1e-8)
         ArrayRemove(outstanding,pos,1);
      else
         outstanding[pos].profit = 0;
      int n = ArraySize(completed);
      ArrayResize(completed,n+1,128);
      completed[n] = record;
      if(record.profit > 0)
      {
         gain += record.profit;
         wins++;
         streak = MathMax(0,streak)+1;
      }
      if(record.profit < 0)
      {
         loss -= record.profit;
         losses++;
         streak = MathMin(0,streak)-1;
      }
      if(timestamp >= day)
         todayProfit += record.profit;
      ArrayResize(curve,n+1,128);
      curve[n] = gain - loss;
      if(InpVisTrades)
         TradeMarks(record);
   }
   processedDeals = total;
   if(!since)
      since = TimeCurrent();
}

void EquityCurve()
{
   int n = ArraySize(curve);
   if(n < 2)
   {
      Label(172,483,"Equity curve builds after the first closed trades",dim,8,5,1);
      return;
   }
   // fu5864 includes zero in the range and samples at most one point per pixel.
   double lo = MathMin(0,curve[ArrayMinimum(curve)]);
   double hi = MathMax(0,curve[ArrayMaximum(curve)]);
   double span = hi-lo < 1e-9 ? 1 : hi-lo;
   int left = Px(26), right = Px(317);
   int top = Px(387)+Px(80), bottom = Px(387)+Px(113);
   int samples = MathMin(n,right-left+1);
   double previous = bottom-(curve[0]-lo)*(bottom-top)/span;
   int start = left;
   for(int i = 1; i < samples; i++)
   {
      int index = (int)MathRound((double)i*(n-1)/(samples-1));
      int end = left+(int)MathRound((double)i*(right-left)/(samples-1));
      double next = bottom-(curve[index]-lo)*(bottom-top)/span;
      double slope = (next-previous)/(end-start);
      double length = MathSqrt(1+slope*slope);
      double radius = 0.8*scale;
      for(int x = start; x < end; x++)
      {
         double edge = previous+(x+0.5-start)*slope;
         for(int y = (int)edge; y < bottom; y++)
            Tint(x,y,theme.accent,0.24*(bottom-y)/(bottom-edge+1));
         int extent = (int)MathCeil((radius+0.5)*length);
         for(int y = (int)edge-extent; y <= (int)edge+extent; y++)
         {
            double distance = MathAbs(y+0.5-edge)/length;
            Tint(x,y,theme.accent,radius+0.5-distance);
         }
      }
      previous = next;
      start = end;
   }
   Dot(317,previous/scale,2.6,theme.light);
}

void Distribution()
{
   int n = ArraySize(completed);
   Label(26,511,"RETURN DISTRIBUTION",muted,6.8,10,0,1);
   double mean = n > 0 ? (gain-loss)/n : 0;
   int w = Label(317,511,Cash(mean,true),SignedColor(mean),7.5,10,2);
   Label(311-w/scale,511,"EXPECTANCY",muted,6.8,10,2,1);
   if(n < 2)
   {
      Label(172,539,"Distribution builds as trades close",dim,8,5,1);
      return;
   }
   double low = 0, high = 0;
   for(int i = 0; i < n; i++)
   {
      low = MathMin(low,completed[i].profit);
      high = MathMax(high,completed[i].profit);
   }
   if(high-low < 1e-9)
      high = low+1;
   int bins[24] = {};
   for(int i = 0; i < n; i++)
   {
      int slot = MathMin(23,(int)(24*(completed[i].profit-low)/(high-low)));
      bins[slot]++;
   }
   int peak = bins[ArrayMaximum(bins)];
   int bottom = Px(387)+Px(170);
   int chartTop = Px(387)+Px(134);
   double gap = 2*scale;
   double pitch = (Px(317)-Px(26)+1+gap)/24;
   for(int i = 0; i < 24; i++)
   {
      int left = Px(26)+(int)MathRound(i*pitch);
      int right = Px(26)+(int)MathRound((i+1)*pitch-gap);
      int height = (int)MathRound((double)(bottom-chartTop-1)*bins[i]/peak);
      color c = low + (high-low)*(i+0.5)/24 < 0 ? negative : positive;
      canvas.LineHorizontal(left,right-1,bottom,ColorToARGB(0x2e2927));
      for(int y = 1; y <= height; y++)
         canvas.LineHorizontal(left,right-1,bottom-y,ColorToARGB(Blend(theme.bottom,c,0.55+0.45*y/height)));
   }
   int zero = Px(26+291*(-low)/(high-low));
   for(int y = chartTop; y < bottom; y += 3)
      canvas.PixelSet(zero,y,ColorToARGB(dim));
   double x = 26 + 291 * (mean-low)/(high-low);
   canvas.LineVertical(Px(x),Px(525),bottom,ColorToARGB(Blend(theme.light,theme.bottom,0.5)));
   Dot(x,525,2.4,theme.light);
}

void PerformanceCard()
{
   int n = ArraySize(completed);
   MqlDateTime dt;
   TimeToStruct(since,dt);
   Label(26,400,"PERFORMANCE",muted,7.5,10,0,1.4);
   Label(317,400,StringFormat("SINCE %02d %s %d",dt.day,months[dt.mon-1],dt.year),dim,7,8,2,1);
   string captions[] = {"NET P/L","WIN RATE","PROFIT FACTOR","MAX DD"};
   double x[] = {26,114,178,254};
   for(int i = 0; i < 4; i++)
      Label(x[i],418,captions[i],muted,6.8,10,0,0.8);
   Label(x[0],432,Cash(gain-loss,true),SignedColor(gain-loss),13);
   Label(x[1],432,n ? Decimal(100.0*wins/n,1)+"%" : "—",ink,13);
   Label(x[2],432,loss > 0 ? Decimal(gain/loss) : (gain > 0 ? "∞" : "—"),theme.accent,13);
   Label(x[3],432,Decimal(worstDD)+"%",ink,13);
   double cursor = 26;
   cursor += Label(cursor,453,"TRADES ",muted,8)/scale;
   cursor += Label(cursor,453,IntegerToString(n),secondary,8)/scale;
   cursor += Label(cursor,453,"   W ",muted,8)/scale;
   cursor += Label(cursor,453,IntegerToString(wins),positive,8)/scale;
   cursor += Label(cursor,453," / L ",muted,8)/scale;
   cursor += Label(cursor,453,IntegerToString(losses),losses ? negative : secondary,8)/scale;
   cursor += Label(cursor,453,"   TODAY ",muted,8)/scale;
   Label(cursor,453,Cash(todayProfit,true),SignedColor(todayProfit),8);
   string run = streak ? (streak > 0 ? "W" : "L") + IntegerToString(MathAbs(streak)) : "—";
   int w = Label(317,453,run,SignedColor(streak),8,8,2);
   Label(312-w/scale,453,"STREAK",muted,8,8,2);
   EquityCurve();
   Distribution();
}

void DrawPanel()
{
   PaintBase();
   Header();
   QuoteCard();
   AccountCard();
   StrategyCard();
   PerformanceCard();
   double unit = pointScale * _Point;
   string footer = "LOT "+Decimal(Lots())+"   SL "+Decimal(4200*unit)+
                   "   TP "+Decimal(500*unit)+"   TRAIL "+Decimal(100*unit);
   Label(16,584,footer,dim,6.8,8,0,0.6);
   string mode = testing ? "BACKTEST" : (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL ? "LIVE" : "DEMO");
   Box(283,577,45,14,7,theme.accent,0.14);
   Label(305.5,584,mode,theme.light,6.5,10,1,0.6);
   Label(277,584,"V4.00",dim,7,8,2);
   canvas.Update(false);
}

// fu5821..5824 chart primitives and the watermark from fu5833.
void StyleObject(string name, bool back, string tip)
{
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,name,OBJPROP_BACK,back);
   ObjectSetString(0,name,OBJPROP_TOOLTIP,tip == "" ? "\n" : tip);
}

void Watermark()
{
   int x = (int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS)/2;
   int y = (int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS)/2;
   if(x <= 0 || y <= 0)
      return;
   for(int i = 0; i < 2; i++)
   {
      string name = i ? "IMPV_WM2" : "IMPV_WM1";
      if(ObjectFind(0,name) < 0)
         ObjectCreate(0,name,OBJ_LABEL,0,0,0);
      ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,name,OBJPROP_ANCHOR,ANCHOR_CENTER);
      ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
      ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y + 38*i);
      ObjectSetString(0,name,OBJPROP_TEXT,i ? "Q U A N T I T A T I V E   X A U   E X E C U T I O N" :
                                              "I M P E R I O N     G O L D");
      ObjectSetString(0,name,OBJPROP_FONT,i ? "Segoe UI" : "Palatino Linotype");
      ObjectSetInteger(0,name,OBJPROP_FONTSIZE,i ? 8 : 30);
      ObjectSetInteger(0,name,OBJPROP_COLOR,Blend(theme.chart,i ? muted : theme.accent,i ? 0.30 : 0.10));
      StyleObject(name,true,"");
   }
}

void Segment(string name, datetime start, double p1, datetime end, double p2,
             color c, string tip, bool area = false)
{
   if(ObjectFind(0,name) < 0)
      ObjectCreate(0,name,area ? OBJ_RECTANGLE : OBJ_TREND,0,start,p1,end,p2);
   ObjectMove(0,name,0,start,p1);
   ObjectMove(0,name,1,end,p2);
   ObjectSetInteger(0,name,OBJPROP_COLOR,c);
   if(area)
      ObjectSetInteger(0,name,OBJPROP_FILL,true);
   else
   {
      ObjectSetInteger(0,name,OBJPROP_RAY_LEFT,false);
      ObjectSetInteger(0,name,OBJPROP_RAY_RIGHT,false);
   }
   StyleObject(name,area,tip);
}

void Note(string name, datetime when, double price, string text, color c,
          string tip, ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT, int size = 8)
{
   if(ObjectFind(0,name) < 0)
      ObjectCreate(0,name,OBJ_TEXT,0,when,price);
   ObjectMove(0,name,0,when,price);
   ObjectSetString(0,name,OBJPROP_TEXT,text);
   ObjectSetString(0,name,OBJPROP_FONT,"Segoe UI Semibold");
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,size);
   ObjectSetInteger(0,name,OBJPROP_COLOR,c);
   ObjectSetInteger(0,name,OBJPROP_ANCHOR,anchor);
   StyleObject(name,false,tip);
}

void TradeMarks(const TradeRecord &trade)
{
   string prefix = "IMPV_T"+IntegerToString(trade.id)+"_";
   color c = SignedColor(trade.profit);
   string tip = (trade.buy ? "BUY  " : "SELL  ")+Decimal(trade.volume)+"   "+
                Decimal(trade.entry,_Digits)+" > "+Decimal(trade.exit,_Digits)+"   "+Cash(trade.profit,true);
   Segment(prefix+"BX",trade.opened,trade.entry,trade.closed,trade.exit,Blend(theme.chart,c,0.15),tip,true);
   Segment(prefix+"LN",trade.opened,trade.entry,trade.closed,trade.exit,c,tip);
   Note(prefix+"IN",trade.opened,trade.entry,"◆",trade.buy ? sky : amber,tip,ANCHOR_CENTER);
   Note(prefix+"OUT",trade.closed,trade.exit,"●",c,tip,ANCHOR_CENTER);
   Note(prefix+"PL",trade.closed,trade.exit,"   "+Cash(trade.profit,true),c,tip);
}

void PositionMarks()
{
   if(!InpVisPosition)
      return;
   if(!displayedCount)
   {
      ObjectsDeleteAll(0,"IMPV_P");
      return;
   }
   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      if(!ManagedPosition(i))
         continue;
      datetime from = (datetime)PositionGetInteger(POSITION_TIME);
      datetime to = TimeCurrent()+PeriodSeconds()*4;
      bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      bool locked = sl > 0 && (buy ? sl > entry : sl < entry);
      string desc = (buy ? "BUY  " : "SELL  ")+Decimal(PositionGetDouble(POSITION_VOLUME))+
                    "   entry  "+Decimal(entry,_Digits);
      Segment("IMPV_PEN",from,entry,to,entry,theme.accent,desc);
      Note("IMPV_PENT",to,entry,"  "+desc,theme.accent,desc);
      if(sl > 0)
      {
         color c = locked ? positive : negative;
         string label = (locked ? "TRAIL " : "SL ")+Decimal(sl,_Digits);
         Segment("IMPV_PRZ",from,entry,to,sl,Blend(theme.chart,c,0.13),
                 locked ? "Locked-profit zone" : "Risk zone",true);
         Segment("IMPV_PSL",from,sl,to,sl,c,"Stop loss");
         Note("IMPV_PSLT",to,sl,"  "+label,c,label);
      }
      if(tp > 0)
      {
         Segment("IMPV_PWZ",from,entry,to,tp,Blend(theme.chart,positive,0.12),"Reward zone",true);
         Segment("IMPV_PTP",from,tp,to,tp,positive,"Take profit");
         Note("IMPV_PTPT",to,tp,"  TP  "+Decimal(tp,_Digits),positive,"Take profit");
      }
      else
      {
         ObjectDelete(0,"IMPV_PWZ");
         ObjectDelete(0,"IMPV_PTP");
         ObjectDelete(0,"IMPV_PTPT");
      }
      break;
   }
}

void SignalMarks()
{
   if(!InpVisSignals)
      return;
   static int oldCount;
   int count = displayedCount ? 0 : activeCount;
   for(int i = count; i < oldCount; i++)
      ObjectsDeleteAll(0,"IMPV_S"+IntegerToString(i)+"_");
   oldCount = count;
   for(int i = 0; i < count; i++)
   {
      Setup rule = setups[active[i]];
      string prefix = "IMPV_S"+IntegerToString(i)+"_";
      datetime base = currentHour - (weekHour-rule.hour)*3600;
      datetime start = base+rule.startSecond, end = base+rule.endSecond;
      bool detecting = TimeCurrent() > start && TimeCurrent() < end;
      double up = TriggerPrice(rule,true), down = TriggerPrice(rule,false);
      if(up == EMPTY_VALUE || down == EMPTY_VALUE)
         continue;
      string id = StringFormat("SIG %02d",i+1);
      string tip = id+"  detection window  "+TimeToString(start,TIME_MINUTES)+" - "+
                   TimeToString(end,TIME_MINUTES)+" server";
      double rsi = ReadIndicator(rsiCache[rule.rsiPeriod],true,rule.rsiPeriod);
      int direction = SignalDirection(rule,rsi);
      color high = rule.reverse ? negative : positive;
      color low = rule.reverse ? positive : negative;
      if(!detecting || !SignalReady(rule,direction,!rule.reverse))
         high = Blend(theme.chart,high,0.45);
      if(!detecting || !SignalReady(rule,direction,(bool)rule.reverse))
         low = Blend(theme.chart,low,0.45);
      string buy = rule.reverse ? "SELL" : "BUY";
      string sell = rule.reverse ? "BUY" : "SELL";
      int shift = rule.shift;
      datetime left = iTime(_Symbol,PERIOD_M30,shift+rule.bars-1);
      datetime right = iTime(_Symbol,PERIOD_M30,shift)+1800;
      double offset = rule.offset*pointScale*_Point;
      datetime lineEnd = MathMax(right,end);
      double padding = MathAbs(up-down)*0.12 + 20*_Point;
      double ceiling = MathMax(up,down)+padding;
      double floor = MathMin(up,down)-padding;
      Segment(prefix+"RG",left,up-offset,right,down+offset,Blend(theme.chart,theme.accent,0.11),
              id+"  lookback range",true);
      Segment(prefix+"WN",start,ceiling,end,floor,Blend(theme.chart,theme.accent,0.075),tip,true);
      Segment(prefix+"UP",left,up,lineEnd,up,high,id+"  trigger   "+buy);
      Segment(prefix+"DN",left,down,lineEnd,down,low,id+"  trigger   "+sell);
      Note(prefix+"UPT",lineEnd,up,"  "+buy+" > "+Decimal(up,_Digits)+"   "+id,high,tip);
      Note(prefix+"DNT",lineEnd,down,"  "+sell+" < "+Decimal(down,_Digits)+"   "+id,low,tip);
      Note(prefix+"WNT",start,ceiling,id+"  ·  DETECTION WINDOW",
           Blend(theme.chart,theme.accent,0.75),tip,ANCHOR_LEFT_LOWER,7);
   }
}

void FilterZones()
{
   if(!InpShowZones)
      return;
   datetime now = TimeCurrent();
   datetime day = (datetime)(now/86400*86400);
   datetime start = day+82500;
   if(now < day+660)
      start -= 86400;
   double top = ChartGetDouble(0,CHART_PRICE_MAX);
   double bottom = ChartGetDouble(0,CHART_PRICE_MIN);
   Segment("IMPV_R",start,top,start+4500,bottom,Blend(theme.chart,muted,0.11),
           "Rollover filter 22:55 - 00:10 server  ·  no new entries",true);
   static int previous;
   int n = ArraySize(newsTimes);
   for(int i = 0; i < n; i++)
   {
      datetime t = newsTimes[i];
      string hint = "News shield  "+TimeToString(t,TIME_MINUTES)+" server  ·  blackout  "+
                    IntegerToString(beforeMinutes)+"m before / "+IntegerToString(afterMinutes)+"m after";
      Segment("IMPV_N"+IntegerToString(i),t-beforeMinutes*60,top,t+afterMinutes*60,bottom,
              Blend(theme.chart,amber,0.13),hint,true);
   }
   for(int i = n; i < previous; i++)
      ObjectDelete(0,"IMPV_N"+IntegerToString(i));
   previous = n;
}

void ApplyChart()
{
   ChartSetInteger(0,CHART_MODE,CHART_CANDLES);
   ChartSetInteger(0,CHART_SHOW_GRID,false);
   if(!InpChartTheme)
   {
      ChartSetInteger(0,CHART_COLOR_BACKGROUND,clrBlack);
      ChartSetInteger(0,CHART_COLOR_CANDLE_BEAR,clrWhite);
      ChartSetInteger(0,CHART_COLOR_CHART_DOWN,clrWhite);
      ChartSetInteger(0,CHART_COLOR_CHART_UP,clrDeepSkyBlue);
      ChartSetInteger(0,CHART_COLOR_CANDLE_BULL,clrDeepSkyBlue);
      return;
   }
   ChartSetInteger(0,CHART_COLOR_BACKGROUND,theme.chart);
   ChartSetInteger(0,CHART_COLOR_FOREGROUND,0x8e7e76);
   ChartSetInteger(0,CHART_COLOR_GRID,0x251c18);
   ChartSetInteger(0,CHART_COLOR_CHART_UP,theme.wick);
   ChartSetInteger(0,CHART_COLOR_CANDLE_BULL,theme.bull);
   ChartSetInteger(0,CHART_COLOR_CHART_DOWN,0x84746c);
   ChartSetInteger(0,CHART_COLOR_CANDLE_BEAR,0x2e2420);
   ChartSetInteger(0,CHART_COLOR_CHART_LINE,theme.wick);
   ChartSetInteger(0,CHART_COLOR_BID,0x786860);
   ChartSetInteger(0,CHART_COLOR_ASK,0x504896);
   ChartSetInteger(0,CHART_SHOW_ASK_LINE,true);
   ChartSetInteger(0,CHART_COLOR_STOP_LEVEL,negative);
   ChartSetInteger(0,CHART_SHOW_VOLUMES,CHART_VOLUME_HIDE);
   ChartSetInteger(0,CHART_SHOW_PERIOD_SEP,false);
   ChartSetInteger(0,CHART_SHOW_OHLC,false);
   ChartSetInteger(0,CHART_SHIFT,true);
   ChartSetDouble(0,CHART_SHIFT_SIZE,16.0);
   if(!testing)
      ChartSetInteger(0,CHART_SHOW_TRADE_HISTORY,false);
   if(InpVisPosition)
      ChartSetInteger(0,CHART_SHOW_TRADE_LEVELS,false);
}

void UpdateDisplay(int count)
{
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   peakEquity = MathMax(peakEquity,equity);
   if(peakEquity > 0)
      worstDD = MathMax(worstDD,(peakEquity-equity)/peakEquity*100);
   uint ms = GetTickCount();
   if(count == displayedCount && !dirty && ms-lastFrame < 250)
      return;
   lastFrame = ms;
   if(dirty || profitDay != (datetime)(TimeCurrent()/86400*86400))
      UpdatePerformance();
   dirty = false;
   displayedCount = count;
   SymbolInfoTick(_Symbol,priceTick);
   ReadState();
   PositionMarks();
   SignalMarks();
   FilterZones();
   if(panelReady)
      DrawPanel();
   ChartRedraw();
}

void InitDisplay()
{
   theme = themes[InpTheme];
   ApplyChart();
   if(!testing)
      ObjectsDeleteAll(0,"IMPV_");
   Watermark();
   peakEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(InpShowDashboard)
   {
      double factors[] = {1,0.90,1.00,1.15,1.30,1.50,1.75,2.00};
      int dpi = (int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
      scale = factors[InpDashScale];
      if(InpDashScale == AutoScale && dpi > 0)
         scale = MathMax(0.85,MathMin(2.5,dpi/96.0));
      ObjectDelete(0,panelName);
      panelReady = canvas.CreateBitmapLabel(0,0,panelName,12,12,Px(344),Px(598),COLOR_FORMAT_ARGB_NORMALIZE);
      if(panelReady)
      {
         ObjectSetInteger(0,panelName,OBJPROP_CORNER,InpDashCorner);
         ObjectSetInteger(0,panelName,OBJPROP_ANCHOR,2*(int)InpDashCorner);
         ObjectSetInteger(0,panelName,OBJPROP_XDISTANCE,12);
         ObjectSetInteger(0,panelName,OBJPROP_YDISTANCE,12);
         StyleObject(panelName,false,"");
         ObjectSetInteger(0,panelName,OBJPROP_ZORDER,1000);
      }
      else
         Print("Imperion Command Center: canvas could not be created, error ",GetLastError());
   }
   if(!testing)
      EventSetTimer(1);
   dirty = true;
   datetime latest;
   UpdateDisplay(ManagedCount(latest));
}

void OnTimer()
{
   if(visual)
   {
      datetime latest;
      UpdateDisplay(ManagedCount(latest));
   }
}

void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(visual && id == CHARTEVENT_CHART_CHANGE)
   {
      Watermark();
      ChartRedraw();
   }
}

void OnTradeTransaction(const MqlTradeTransaction &transaction,const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(visual && transaction.type == TRADE_TRANSACTION_DEAL_ADD)
      dirty = true;
}

void CloseDisplay()
{
   if(!testing)
      EventKillTimer();
   if(panelReady)
      canvas.Destroy();
   if(!testing)
      ObjectsDeleteAll(0,"IMPV_");
   ChartRedraw();
}
