import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock, patch

spec = importlib.util.spec_from_file_location('picker', Path(__file__).with_name('SimulatorPhotoPicker.py'))
picker = importlib.util.module_from_spec(spec); spec.loader.exec_module(picker)

class PickerRecoveryTests(unittest.TestCase):
    def process(self):
        process = Mock(); process.poll.return_value = None
        return process
    def test_new_request_replaces_stale_picker(self):
        coordinator = picker.PickerCoordinator(); first, second = self.process(), self.process()
        with patch.object(picker.subprocess, 'Popen', side_effect=[first, second]):
            coordinator.start('first', Path('/tmp/first'))
            coordinator.start('second', Path('/tmp/second'))
        first.terminate.assert_called_once()
        self.assertEqual(coordinator.status(), 'second')
    def test_old_request_cleanup_cannot_clear_new_picker(self):
        coordinator = picker.PickerCoordinator(); first, second = self.process(), self.process()
        with patch.object(picker.subprocess, 'Popen', side_effect=[first, second]):
            coordinator.start('first', Path('/tmp/first'))
            coordinator.start('second', Path('/tmp/second'))
        coordinator.complete('first', first)
        coordinator.cancel('first')
        second.terminate.assert_not_called()
        self.assertEqual(coordinator.status(), 'second')
    def test_cancel_closes_matching_picker(self):
        coordinator = picker.PickerCoordinator(); process = self.process()
        with patch.object(picker.subprocess, 'Popen', return_value=process):
            coordinator.start('request', Path('/tmp/result'))
        coordinator.cancel('request')
        process.terminate.assert_called_once()
        self.assertIsNone(coordinator.status())
    def test_cancel_before_start_does_not_open_dialog(self):
        coordinator = picker.PickerCoordinator(); coordinator.cancel('request')
        with patch.object(picker.subprocess, 'Popen') as create:
            self.assertIsNone(coordinator.start('request', Path('/tmp/result')))
        create.assert_not_called()

if __name__ == '__main__': unittest.main()
