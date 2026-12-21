"""Fixed-price TP and session timing regression tests, no network."""
import unittest

import numpy as np

from research import Config, Market
from session_research import (TARGET, WINDOWS, event_study, execute_tp5,
                              segment_ends, signal_configs, trade_metrics)
from test_research import synthetic


class SessionSignals(unittest.TestCase):
    def test_all_session_does_not_change_old_session_signals(self):
        raw = synthetic(5000)
        m = object.__new__(Market)
        m.raw, m.idx, m.cache = raw, raw.index, {}
        all_sig, _ = m.signals(Config("tma", 3, 0, "all", 1., 1.))
        old_sig, _ = m.signals(Config("tma", 3, 0, "wide", 1., 1.))
        allowed = (m.idx.hour >= 1) & (m.idx.hour < 20)
        np.testing.assert_array_equal(all_sig[allowed], old_sig[allowed])
        self.assertTrue((old_sig[~allowed] == 0).all())

    def test_scope_predeclared(self):
        self.assertEqual(TARGET, 5.)
        self.assertEqual(len(list(signal_configs())), 44)
        self.assertEqual(len(WINDOWS), 31)
        self.assertEqual(len({c.key for c in signal_configs()}), 44)


class EventStudy(unittest.TestCase):
    def calculate(self, bars, side=1, ts=None, horizon=2, spread=.2, hi=None):
        bars = np.array(bars, float)
        n = len(bars)
        ts = np.arange(n, dtype=np.int64)*60 if ts is None else np.array(ts, np.int64)
        signal = np.zeros(n, np.int8)
        signal[0] = side
        return event_study(bars, np.full(n, spread), signal, np.array([0]),
                           segment_ends(ts), 0, n if hi is None else hi,
                           np.array([horizon], np.int64))

    def test_price_plus_five_is_not_account_five(self):
        e = self.calculate([[100, 101, 99, 100], [100, 105, 99, 104]])[0]
        self.assertEqual(e[3], 1)
        self.assertEqual(e[4], 1)  # raw Bid reached +5
        self.assertEqual(e[5], 0)  # not +5 from ask/slippage-inclusive fill
        self.assertEqual(e[9], 1)

    def test_short_executable_target_uses_ask(self):
        e = self.calculate([[100, 101, 99, 100], [100, 101, 95, 96]], side=-1)[0]
        self.assertEqual(e[4], 1)
        self.assertEqual(e[5], 0)

    def test_both_directions_can_reach_five(self):
        e = self.calculate([[100, 106, 94, 100]], horizon=1)[0]
        self.assertEqual(e[4], 1)
        self.assertEqual(e[6], 1)
        self.assertEqual(e[7], 6.)
        self.assertEqual(e[8], 6.)

    def test_gap_is_censored_without_future_interpolation(self):
        e = self.calculate([[100, 101, 99, 100], [100, 110, 99, 109]], ts=[0, 3600])[0]
        self.assertEqual(e[3], 0)
        self.assertEqual(e[4], 0)
        self.assertEqual(e[7], 1.)

    def test_split_boundary_is_censored(self):
        e = self.calculate([[100, 101, 99, 100], [100, 110, 99, 109]], hi=1)[0]
        self.assertEqual(e[3], 0)
        self.assertEqual(e[4], 0)


class ExecutionTP5(unittest.TestCase):
    def run_case(self, bars, side=1, ts=None, clock=None, stop=5., hold=120, weekday=None):
        bars = np.array(bars, float)
        n = len(bars)
        sig = np.zeros(n, np.int8)
        sig[0] = side
        return execute_tp5(bars, np.full(n, .2),
                           np.arange(n, dtype=np.int64)*60 if ts is None else np.array(ts, np.int64),
                           np.full(n, 600, np.int64) if clock is None else np.array(clock, np.int64),
                           np.zeros(n, np.int64) if weekday is None else np.array(weekday, np.int64),
                           sig, np.array([0]), 0, n, (1 << 24)-1, stop, hold)

    def test_tp_is_five_from_actual_fill_net_four_ninety(self):
        t = self.run_case([[100, 101, 99, 100], [101, 106, 100, 105]])[0]
        self.assertAlmostEqual(t[3], 100.23)
        self.assertAlmostEqual(t[4], 105.20)
        self.assertAlmostEqual(t[5], 4.90)
        self.assertEqual(t[6], 2)

    def test_short_stop_uses_ask_and_costs(self):
        t = self.run_case([[100, 101, 99, 100], [100, 104.9, 99, 103]], side=-1)[0]
        self.assertEqual(t[6], 1)
        self.assertAlmostEqual(t[5], -5.10)

    def test_stop_first_if_both_hit(self):
        t = self.run_case([[100, 110, 90, 100]])[0]
        self.assertEqual(t[6], 1)
        self.assertEqual(t[7], 1)

    def test_scheduled_cut_at_open_not_end_of_bar(self):
        t = self.run_case([[100, 101, 99, 100], [101, 110, 90, 101]], clock=[1244, 1245])[0]
        self.assertEqual(t[6], 4)
        self.assertAlmostEqual(t[4], 100.97)

    def test_maintenance_entry_is_blocked(self):
        t = self.run_case([[100, 101, 99, 100]], clock=[1260])
        self.assertEqual(len(t), 0)

    def test_night_window_can_cross_midnight(self):
        t = self.run_case([[100, 101, 99, 100], [101, 106, 100, 105]], clock=[1439, 0])[0]
        self.assertEqual(t[6], 2)

    def test_unexpected_gap_exits_at_next_open(self):
        t = self.run_case([[100, 101, 99, 100], [101, 110, 90, 101]], ts=[0, 180])[0]
        self.assertEqual(t[6], 5)
        self.assertAlmostEqual(t[4], 100.97)

    def test_gap_stop_is_filled_at_worse_open(self):
        t = self.run_case([[100, 101, 99, 100], [90, 95, 89, 90]], ts=[0, 180])[0]
        self.assertEqual(t[6], 1)
        self.assertAlmostEqual(t[4], 89.97)

    def test_swap_proxy_wednesday_long(self):
        t = self.run_case([[100, 101, 99, 100], [101, 102, 100, 101]],
                          ts=[0, 3600], weekday=[2, 3])[0]
        self.assertAlmostEqual(t[8], 3*.4683)
        self.assertEqual(t[6], 5)

    def test_hold_uses_wall_clock(self):
        # Contiguous path avoids gap branch; next bar at60min is time exit before its range.
        bars = [[100, 101, 99, 100]]*60+[[101, 110, 90, 101]]
        t = self.run_case(bars, hold=60)[0]
        self.assertEqual(t[6], 3)
        self.assertEqual(t[1], 60)

    def test_drawdown_includes_starting_equity(self):
        t = np.zeros((3, 10))
        t[:, 5] = [-5, -5, 15]
        self.assertAlmostEqual(trade_metrics(t, 5.)["max_dd_price"], 10.)


if __name__ == "__main__":
    unittest.main()
