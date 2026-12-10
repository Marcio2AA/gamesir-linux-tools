"""G7 Pro Save must not silently drop edits when the write can't reach the pad.

Before the fix, applyConfig() cleared the pending edits and folded them into the
cache before writing; when write_reg was refused (no claimed USB session, e.g.
the udev rule was missing so libusb could not open the device) the status was
blanked and the edits were gone.
"""
import os
import sys
import time
import unittest
from pathlib import Path
from unittest.mock import patch

os.environ.setdefault('QT_QPA_PLATFORM', 'offscreen')
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from PySide6.QtGui import QGuiApplication

import controller_profile as profiles
from bridge import GamesirBridge
from gs_state import state

KEY = ('g7', 0x20, 'sleep_minutes')


class G7SaveFailure(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QGuiApplication.instance() or QGuiApplication([])

    def setUp(self):
        self.old_state = dict(state)
        profiles.set_active(profiles.G7_PRO)
        state.update(profile=1, edit_profile=1, selected='t', driving='t',
                     config_claimed=True, g7_pad_absent=False, connected=True)
        self.bridge = GamesirBridge()
        for timer in (self.bridge._input_timer, self.bridge._status_timer,
                      self.bridge._light_timer, self.bridge._sensor_timer):
            timer.stop()

    def tearDown(self):
        self.bridge.deleteLater()
        state.clear()
        state.update(self.old_state)
        profiles.set_active(None)

    def _wait(self):
        deadline = time.time() + 5
        while self.bridge._backup_busy and time.time() < deadline:
            time.sleep(0.02)
        self.assertFalse(self.bridge._backup_busy)

    def test_unclaimed_session_refuses_with_reason_and_keeps_edit(self):
        state.update(config_claimed=False, access='no-access', driving=None)
        self.bridge.setG7Extra('sleep_minutes', 5)
        with patch('vendors.gamesir.control.write_reg') as write:
            self.bridge.applyConfig()
            time.sleep(0.1)
            write.assert_not_called()
        self.assertIn('udev', self.bridge.applyStatus)
        self.assertIn(KEY, self.bridge._pending)

    def test_refused_write_reports_failure_and_keeps_edit(self):
        self.bridge.setG7Extra('sleep_minutes', 5)
        with patch('vendors.gamesir.control.write_reg', return_value=False), \
                patch.object(self.bridge, '_verify_applied'):
            self.bridge.applyConfig()
            self._wait()
        self.assertIn('Write failed', self.bridge.applyStatus)
        self.assertIn(KEY, self.bridge._pending)

    def test_successful_write_clears_the_edit(self):
        self.bridge.setG7Extra('sleep_minutes', 5)
        with patch('vendors.gamesir.control.write_reg', return_value=True) as write, \
                patch.object(self.bridge, '_verify_applied'):
            self.bridge.applyConfig()
            self._wait()
        write.assert_called_once()
        self.assertNotIn(KEY, self.bridge._pending)

    def test_keyboard_bind_refused_on_cable(self):
        state.update(wired=True, profile=1, edit_profile=2)
        self.bridge._queue(0x00B2, [0x01, 0x51], 'Rebind L4', 'R')   # L4 -> keyboard R
        with patch('vendors.gamesir.control.write_reg') as write:
            self.bridge.applyConfig()
            time.sleep(0.1)
            write.assert_not_called()
        self.assertIn('dongle', self.bridge.applyStatus)
        self.assertIn('L4', self.bridge.applyStatus)
        self.assertTrue(self.bridge._pending)

    def test_keyboard_bind_refused_on_running_profile(self):
        state.update(wired=False, profile=1, edit_profile=1)
        self.bridge._queue(0x00B2, [0x01, 0x51], 'Rebind L4', 'R')
        with patch('vendors.gamesir.control.write_reg') as write:
            self.bridge.applyConfig()
            time.sleep(0.1)
            write.assert_not_called()
        self.assertIn('running', self.bridge.applyStatus)
        self.assertTrue(self.bridge._pending)

    def test_keyboard_binds_go_last_one_per_session(self):
        state.update(wired=False, profile=1, edit_profile=2)
        self.bridge._queue(0x00B2, [0x01, 0x51], 'Rebind L4', 'R')   # keyboard
        self.bridge._queue(0x00C0, [0x01, 0x52], 'Rebind R4', 'T')   # keyboard
        self.bridge._queue(0x007A, [0x01, 0x0A], 'Rebind A', 'B')    # gamepad
        order = []
        sessions = []

        def write(bank, addr, data, write_style=None, gen=None):
            order.append((addr, gen))
            return True

        def new_session(gen, timeout=10.0):
            sessions.append(gen)
            return gen + 100

        with patch('vendors.gamesir.control.write_reg', side_effect=write), \
                patch.object(self.bridge, '_g7_new_session', side_effect=new_session), \
                patch.object(self.bridge, '_verify_applied'):
            self.bridge.applyConfig()
            self._wait()
        self.assertEqual([a for a, _g in order], [0x007A, 0x00B2, 0x00C0])
        # one new session before the 2nd keyboard bind, one to verify after
        self.assertEqual(len(sessions), 2)
        self.assertNotEqual(order[1][1], order[2][1])
        self.assertFalse(self.bridge._pending)

    def test_gamepad_bind_still_writes(self):
        self.bridge._queue(0x00B2, [0x01, 0x09], 'Rebind L4', 'A')   # L4 -> A
        with patch('vendors.gamesir.control.write_reg', return_value=True) as write, \
                patch.object(self.bridge, '_verify_applied'):
            self.bridge.applyConfig()
            self._wait()
        write.assert_called_once()
        self.assertFalse(self.bridge._pending)


if __name__ == '__main__':
    unittest.main()
