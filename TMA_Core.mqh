//+------------------------------------------------------------------+
//|                                                     TMA_Core.mqh |
//|  Shared Triangular MA engine used by TMA_Indicator and           |
//|  SMC_Signal_Suite, so both always compute the SAME formula.      |
//|                                                                  |
//|  Formula (all arrays CHRONOLOGICAL: 0 = oldest, n-1 = newest):   |
//|    pass 0  sm[i]  = LWMA_sp (price)   weights (sp-j)^smLambda    |
//|    pass 1  p1[i]  = LWMA_P  (sm)      weights (P-j)^lambda       |
//|    pass 2  tma[i] = LWMA_P  (p1)      weights (P-j)^lambda       |
//|  j = 0 is the newest bar of the window.                          |
//|  smoothPeriod = 1 means "no pre-smoothing" (sm = price).         |
//|                                                                  |
//|  Undefined (warm-up) bars are written as EMPTY_VALUE.            |
//|  First valid TMA index = (sp-1) + 2*(P-1).                       |
//|                                                                  |
//|  Each value is computed from its own window (O(P)), so there is  |
//|  no prefix-sum / running-sum floating point drift on long        |
//|  histories.                                                      |
//+------------------------------------------------------------------+
#ifndef TMA_CORE_MQH
#define TMA_CORE_MQH

class CTmaCalc
  {
private:
   int    m_p;
   int    m_sp;
   double m_w[];
   double m_sw[];
   double m_wsum;
   double m_swsum;

public:
                     CTmaCalc() : m_p(0), m_sp(1), m_wsum(0.0), m_swsum(0.0) {}

   bool              Init(const int period, const double lambda,
                          const int smoothPeriod, const double smoothLambda)
     {
      if(period < 2 || smoothPeriod < 1 || lambda <= 0.0 || smoothLambda <= 0.0)
         return false;

      m_p  = period;
      m_sp = smoothPeriod;

      ArrayResize(m_w, m_p);
      m_wsum = 0.0;
      for(int j = 0; j < m_p; j++)
        {
         m_w[j] = MathPow((double)(m_p - j), lambda);
         m_wsum += m_w[j];
        }

      ArrayResize(m_sw, m_sp);
      m_swsum = 0.0;
      for(int j = 0; j < m_sp; j++)
        {
         m_sw[j] = MathPow((double)(m_sp - j), smoothLambda);
         m_swsum += m_sw[j];
        }
      return true;
     }

   //--- first index (chronological) at which the final TMA is defined
   int               FirstValid() const
     {
      return (m_sp - 1) + 2 * (m_p - 1);
     }

   //--- compute sm[i], p1[i], tma[i] for bar i. Earlier bars must already
   //    have been processed in ascending order (or be unchanged).
   void              Update(const int i, const double &price[],
                            double &sm[], double &p1[], double &tma[]) const
     {
      //--- pass 0: price pre-smoothing
      if(i >= m_sp - 1)
        {
         if(m_sp == 1)
            sm[i] = price[i];
         else
           {
            double s = 0.0;
            for(int j = 0; j < m_sp; j++)
               s += m_sw[j] * price[i - j];
            sm[i] = s / m_swsum;
           }
        }
      else
         sm[i] = EMPTY_VALUE;

      //--- pass 1
      if(i >= (m_sp - 1) + (m_p - 1))
        {
         double s = 0.0;
         for(int j = 0; j < m_p; j++)
            s += m_w[j] * sm[i - j];
         p1[i] = s / m_wsum;
        }
      else
         p1[i] = EMPTY_VALUE;

      //--- pass 2: final TMA
      if(i >= FirstValid())
        {
         double s = 0.0;
         for(int j = 0; j < m_p; j++)
            s += m_w[j] * p1[i - j];
         tma[i] = s / m_wsum;
        }
      else
         tma[i] = EMPTY_VALUE;
     }
  };

#endif
//+------------------------------------------------------------------+
