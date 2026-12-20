"""Deterministic causality and execution regression tests (no network)."""
import shutil
import unittest

import numpy as np
import pandas as pd

from research import (Config, Market, bars_from_minutes, execute, features,
                      grid, inside_workspace, lwma, metrics, research_metadata, smc_swing, tma)
from verify_results import CompiledTmaCore


class Indicators(unittest.TestCase):
    def test_lwma_newest_has_highest_weight(self):
        result = lwma(np.array([1., 2., 3., 4.]), 3)
        self.assertTrue(np.isnan(result[:2]).all())
        np.testing.assert_allclose(result[2:], [14/6, 20/6])

    def test_tma_first_valid_and_constant(self):
        x = tma(np.ones(80), period=14, smooth=3)
        self.assertTrue(np.isnan(x[:28]).all())
        np.testing.assert_allclose(x[28:], 1.)

    def test_tma_prefix_invariance(self):
        rng = np.random.default_rng(9)
        x = rng.normal(size=400)
        np.testing.assert_allclose(tma(x)[:220], tma(x[:220]), equal_nan=True)
        changed = x.copy()
        changed[220:] += 10000
        np.testing.assert_allclose(tma(x)[:220], tma(changed)[:220], equal_nan=True)

    def test_ema_tma_smc_and_atr_features_are_causal(self):
        raw = synthetic(3000)
        full = features(raw, 3)
        prefix = features(raw.iloc[:1500], 3)
        pd.testing.assert_frame_equal(full.loc[prefix.index], prefix)

    def test_partial_and_missing_bars_are_not_filled(self):
        raw = synthetic(11)
        self.assertEqual(len(bars_from_minutes(raw, 5)), 2)
        self.assertEqual(len(bars_from_minutes(raw.drop(raw.index[2]), 5)), 1)
        self.assertEqual(features(raw, 5).index[0], raw.index[5])

    def test_smc_never_retroactively_fills_a_pivot(self):
        high = np.array([12., 11., 10., 13., 14., 12., 11., 15., 16.])
        low = high-2
        close = high-.5
        full = smc_swing(high, low, close, 2)
        for k in range(1, len(high)):
            np.testing.assert_array_equal(full[:k], smc_swing(high[:k], low[:k], close[:k], 2))

    def test_signal_and_htf_prefix_invariance(self):
        raw = synthetic(22000)
        def mk(frame):
            market = object.__new__(Market)
            market.raw, market.idx, market.cache = frame, frame.index, {}
            return market
        config = Config("tma", 3, 60, "wide", 2., 2.)
        a, b = mk(raw), mk(raw.iloc[:20000])
        sa, ra = a.signals(config)
        sb, rb = b.signals(config)
        np.testing.assert_array_equal(sa[:len(sb)], sb)
        np.testing.assert_allclose(ra[:len(rb)], rb)
        # At HH:59 there cannot be an HTF observation from HH:00..59 yet.
        h = a.feat(60)
        self.assertEqual(h.index[0], pd.Timestamp("2024-01-01 01:00"))

    def test_grid_count_and_htf_order(self):
        configs = list(grid())
        self.assertEqual(len(configs), 528)
        self.assertTrue(all(c.htf == 0 or c.htf > c.tf for c in configs))
        self.assertEqual(len({c.key for c in configs}), 528)

    def test_paths_cannot_escape_workspace(self):
        with self.assertRaises(ValueError):
            inside_workspace("/tmp/escape")


@unittest.skipUnless(shutil.which("g++"), "Compiled core checks require g++ (C++17)")
class SuppliedCore(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.context = CompiledTmaCore()
        cls.core = cls.context.__enter__()

    @classmethod
    def tearDownClass(cls):
        cls.context.__exit__(None, None, None)

    def test_default_and_nondefault_parameters(self):
        values = synthetic(500).close.to_numpy()
        for p, lam, sp, slam in ((14, 1., 1, 5.), (2, 1., 1, 1.),
                                (10, .5, 3, 2.), (20, 2., 5, 5.)):
            with self.subTest(p=p, lam=lam, smooth=sp):
                first, actual = self.core.calculate(values, p, lam, sp, slam)
                expected = tma(values, p, lam, sp, slam)
                self.assertEqual(first, sp-1+2*(p-1))
                np.testing.assert_allclose(actual, expected, rtol=0, atol=1e-9, equal_nan=True)

    def test_actual_core_does_not_change_closed_prefix(self):
        values = synthetic(500).close.to_numpy()
        _, full = self.core.calculate(values)
        _, prefix = self.core.calculate(values[:250])
        np.testing.assert_array_equal(full[:250], prefix)
        altered = values.copy()
        altered[250:] += 10000
        _, changed = self.core.calculate(altered)
        np.testing.assert_array_equal(full[:250], changed[:250])

    def test_core_rejects_invalid_period(self):
        import subprocess
        with self.assertRaises(subprocess.CalledProcessError):
            self.core.calculate(np.ones(20), period=1)

    def test_symbol_snapshot_does_not_assert_unknown_costs(self):
        metadata = research_metadata()
        evidence = metadata["symbol_evidence"]
        self.assertEqual(evidence["digits"], 3)
        self.assertEqual(evidence["point_from_digits"], .001)
        self.assertEqual(evidence["contract_size_xau"], 100)
        self.assertFalse(evidence["commission_confirmed"])
        self.assertFalse(evidence["slippage_confirmed"])
        self.assertFalse(evidence["historical_settings_verified"])
        self.assertFalse(metadata["assumptions"]["TMA_core_missing"])


class Execution(unittest.TestCase):
    def run_case(self, bars, side=1, spread=.2, slip=.03, commission=.07,
                 rr=1.5, stop=2., seconds=None, hour=None, minute=None):
        n = len(bars)
        sig = np.zeros(n, np.int8)
        sig[0] = side
        return execute(np.array(bars, float), np.full(n, spread),
                       np.arange(n, dtype=np.int64)*60 if seconds is None else np.array(seconds, np.int64),
                       np.full(n, 10, np.int64) if hour is None else np.array(hour, np.int64),
                       np.arange(n, dtype=np.int64) if minute is None else np.array(minute, np.int64),
                       sig, np.ones(n), 0, n, stop, rr, commission, slip, 120)

    def test_long_target_includes_bid_ask_commission_and_slippage(self):
        t = self.run_case([[100, 100.2, 99.9, 100], [100, 104, 100, 103]])
        self.assertEqual(len(t), 1)
        self.assertAlmostEqual(t[0, 3], 100.23)
        self.assertAlmostEqual(t[0, 4], 103.20)
        self.assertAlmostEqual(t[0, 6], 2.90)
        self.assertAlmostEqual(t[0, 7], 1.45)
        self.assertEqual(t[0, 8], 2)

    def test_short_stop_uses_ask_not_bid(self):
        t = self.run_case([[100, 100.1, 99.9, 100], [100, 101.8, 99, 101.5]], side=-1)
        self.assertEqual(t[0, 8], 1)  # bid high < 101.97, ask high > stop
        self.assertAlmostEqual(t[0, 6], -2.10)

    def test_both_levels_means_stop_first(self):
        t = self.run_case([[100, 105, 95, 100]])
        self.assertEqual(t[0, 8], 1)
        self.assertEqual(t[0, 9], 1)
        self.assertLess(t[0, 7], -1.)

    def test_gap_stop_is_not_filled_at_stale_level(self):
        t = self.run_case([[100, 100.3, 99.8, 100], [95, 96, 94, 95]])
        self.assertAlmostEqual(t[0, 4], 94.97)
        self.assertLess(t[0, 7], -2.)

    def test_gap_target_never_gets_open_windfall(self):
        t = self.run_case([[100, 100.3, 99.8, 100], [110, 111, 109, 110]])
        self.assertAlmostEqual(t[0, 4], 103.20)

    def test_time_exit_uses_wall_clock_not_number_of_bars(self):
        t = self.run_case([[100, 100.3, 99.8, 100], [100, 100.3, 99.8, 100]], seconds=[0, 121*60])
        self.assertEqual(t[0, 8], 3)
        self.assertLess(t[0, 7], 0)

    def test_session_flat_at_2059_close(self):
        t = self.run_case([[100, 100.3, 99.8, 100], [100, 101, 99.9, 100.5]],
                          hour=[19, 20], minute=[59, 59])
        self.assertEqual(t[0, 8], 4)
        self.assertAlmostEqual(t[0, 4], 100.47)

    def test_expensive_entry_is_rejected(self):
        t = self.run_case([[100, 101, 99, 100]], spread=1.)
        self.assertEqual(len(t), 0)

    def test_no_entry_during_rollover_window(self):
        t = self.run_case([[100, 101, 99, 100]], hour=[20])
        self.assertEqual(len(t), 0)

    def test_drawdown_includes_initial_zero_equity(self):
        t = np.zeros((3, 10))
        t[:, 7] = [-1., -1., 3.]
        m = metrics(t)
        self.assertAlmostEqual(m["max_dd_r"], 2.)
        self.assertAlmostEqual(m["pf"], 1.5)


def synthetic(n):
    rng = np.random.default_rng(25)
    close = 2000+np.cumsum(rng.normal(0, .5, n))
    op = np.r_[close[0], close[:-1]]
    return pd.DataFrame({"open": op, "high": np.maximum(op, close)+.2,
                         "low": np.minimum(op, close)-.2, "close": close,
                         "spread": np.full(n, 112.)},
                        index=pd.date_range("2024-01-01", periods=n, freq="min"))


if __name__ == "__main__":
    unittest.main()
